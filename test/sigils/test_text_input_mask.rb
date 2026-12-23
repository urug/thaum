# frozen_string_literal: true

require "test_helper"
require "pp"
require "thaum/test"
require "thaum/minitest"

# mask: draws one mask glyph per grapheme cluster in place of the value.
# The real text stays in +value+ and nowhere else: not on screen, not in
# inspect, not in the events the field emits.
class TestTextInputMask < Minitest::Test
  SECRET = "hunter2"

  def theme = Thaum::Themes[:catppuccin_mocha]

  def render(input, width: 10, focused: false)
    buffer = Thaum::Rendering::Buffer.new(width: width, height: 1)
    canvas = Thaum::Rendering::Canvas.new(buffer: buffer, rect: Thaum::Rect.new(x: 0, y: 0, width: width, height: 1))
    input.singleton_class.remove_method(:focused?) if input.singleton_methods.include?(:focused?)
    input.define_singleton_method(:focused?) { focused }
    input.render(canvas: canvas, theme: theme)
    [buffer, buffer.cursor&.first]
  end

  def recording(input)
    emitted = []
    input.define_singleton_method(:emit) { |e| emitted << e }
    emitted
  end

  def test_value_is_drawn_masked
    input = Thaum::TextInput.new(value: SECRET, mask: "*")
    buffer, = render(input)

    assert_equal "*******   ", buffer.row_text(y: 0)
    assert_equal SECRET, input.value
    assert_snapshot(actual: buffer.to_ansi_snapshot, name: "text_input/masked")
  end

  def test_each_cluster_is_one_mask_column_whatever_its_own_width
    # あ is 2 columns and 👍🏽 is 2 codepoints; masked, each is one "*".
    input = Thaum::TextInput.new(value: "aあ👍🏽", mask: "*")
    buffer, cursor_x = render(input, focused: true)

    assert_equal "***", buffer.row_text(y: 0).rstrip
    assert_equal 3, cursor_x
  end

  def test_scrolling_is_measured_in_mask_columns
    # 12 wide glyphs are 24 columns, but 12 masked ones are 12. A 10-column
    # field shows the last 9 masks and the cursor in the last column.
    input = Thaum::TextInput.new(value: "あ" * 12, mask: "*")
    buffer, cursor_x = render(input, focused: true)

    assert_equal "********* ", buffer.row_text(y: 0)
    assert_equal 9, cursor_x
  end

  def test_typed_text_is_masked
    input = Thaum::TextInput.new(mask: "•")
    "ab".each_char { |c| input.on_key(Thaum::KeyEvent.new(key: c)) }
    buffer, = render(input)

    assert_equal "••", buffer.row_text(y: 0).rstrip
    assert_equal "ab", input.value
  end

  def test_placeholder_is_not_masked
    buffer, = render(Thaum::TextInput.new(mask: "*", placeholder: "Password"))

    assert_equal "Password", buffer.row_text(y: 0).rstrip
  end

  def test_mask_can_be_turned_off_and_on
    input = Thaum::TextInput.new(value: "ab", mask: "*")
    input.mask = nil
    shown, = render(input)
    input.mask = "*"
    hidden, = render(input)

    assert_equal "ab", shown.row_text(y: 0).rstrip
    assert_equal "**", hidden.row_text(y: 0).rstrip
    assert_equal "*", input.mask
  end

  def test_mask_must_be_one_single_column_glyph
    ["", "**", "あ", "e\u0301\u0301x", :star, 1].each do |bad|
      error = assert_raises(ArgumentError, bad.inspect) { Thaum::TextInput.new(mask: bad) }
      assert_match(/mask must be one single-column character or nil/, error.message)
      refute_includes error.message, SECRET
    end
    assert_raises(ArgumentError) { Thaum::TextInput.new(mask: "*").mask = "ab" }
  end

  # One copy per cluster only works if copies stay apart: a heart with a
  # trailing zero-width joiner is one column alone, but two of them fuse.
  def test_mask_whose_copies_fuse_into_one_cluster_is_refused
    error = assert_raises(ArgumentError) { Thaum::TextInput.new(mask: "\u2764\u200d") }
    assert_match(/mask must be one single-column character or nil/, error.message)
  end

  def test_inspect_does_not_show_the_value
    input = Thaum::TextInput.new(value: SECRET, mask: "*")

    refute_includes input.inspect, SECRET
    refute_includes input.pretty_inspect, SECRET
    refute_includes input.to_s, SECRET
  end

  def test_unmasked_inspect_still_shows_the_value
    assert_includes Thaum::TextInput.new(value: "plain").inspect, "plain"
  end

  def test_events_from_a_masked_field_carry_the_value_but_do_not_show_it
    input = Thaum::TextInput.new(value: "hunter", mask: "*")
    emitted = recording(input)
    input.on_key(Thaum::KeyEvent.new(key: "2"))
    input.on_key(Thaum::KeyEvent.new(key: :enter))

    changed, submitted = emitted
    [changed, submitted].each do |event|
      assert_equal SECRET, event.value
      assert_equal SECRET, event.to_h[:value]
      refute_includes event.inspect, SECRET
      refute_includes event.to_s, SECRET
      refute_includes event.pretty_inspect, SECRET
    end
  end

  def test_events_from_an_unmasked_field_show_their_value
    input = Thaum::TextInput.new(value: "plai")
    emitted = recording(input)
    input.on_key(Thaum::KeyEvent.new(key: "n"))

    assert_includes emitted.first.inspect, "plain"
  end

  class SilentApp
    include Thaum::App

    def initialize = @input = Thaum::TextInput.new(mask: "*")
    def on_mount = focus(@input)
    def partition = vertical { region(height: :fill) { @input } }
  end

  def test_unhandled_events_from_a_masked_field_do_not_leak_to_stderr
    _, err = capture_io do
      Thaum::Test::Harness.run(SilentApp.new, cols: 20, rows: 3) do |h|
        h.type(SECRET).key(:enter)

        refute_includes h.text, SECRET
      end
    end

    assert_match(/unhandled event/, err) # the warning still names the event
    refute_includes err, SECRET
    refute_includes err, "hunter"
  end
end
