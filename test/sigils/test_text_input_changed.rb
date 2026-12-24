# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# TextInput emits ChangedEvent once for each edit that changes the value,
# carrying the new value. Programmatic changes (new, clear) stay quiet, as
# Checkbox#indeterminate= and TextArea#value= do.
class TestTextInputChanged < Minitest::Test
  def key(name, **) = Thaum::KeyEvent.new(key: name, **)
  def paste(text) = Thaum::PasteEvent.new(text: text)

  def recording(input)
    emitted = []
    input.define_singleton_method(:emit) { |e| emitted << e }
    emitted
  end

  def changes(emitted) = emitted.grep(Thaum::TextInput::ChangedEvent).map(&:value)

  def test_typing_emits_one_change_per_character
    input = Thaum::TextInput.new
    emitted = recording(input)
    input.on_key(key("a"))
    input.on_key(key("b"))

    assert_equal %w[a ab], changes(emitted)
    assert_equal emitted.size, changes(emitted).size
  end

  def test_backspace_and_delete_emit_the_new_value
    input = Thaum::TextInput.new(value: "abc")
    emitted = recording(input)
    input.on_key(key(:backspace))
    input.on_key(key(:home))
    input.on_key(key(:delete))

    assert_equal %w[ab b], changes(emitted)
  end

  def test_edits_that_change_nothing_emit_nothing
    input = Thaum::TextInput.new(value: "ab")
    emitted = recording(input)
    input.on_key(key(:delete)) # at the end
    input.on_key(key(:home))
    input.on_key(key(:backspace)) # at the start
    input.on_key(key(:right))
    input.on_key(key(:end))
    input.on_paste(paste("\x03"))

    assert_empty emitted
  end

  def test_paste_emits_one_change
    input = Thaum::TextInput.new(value: "a")
    emitted = recording(input)
    input.on_paste(paste("bcd"))

    assert_equal %w[abcd], changes(emitted)
  end

  def test_enter_emits_submit_and_no_change
    input = Thaum::TextInput.new(value: "a")
    emitted = recording(input)
    input.on_key(key(:enter))

    assert_equal [Thaum::TextInput::SubmittedEvent], emitted.map(&:class)
  end

  def test_shortcuts_emit_no_change
    input = Thaum::TextInput.new(value: "a")
    emitted = recording(input)
    input.on_key(key("s", ctrl: true))

    assert_equal [Thaum::KeyEvent], emitted.map(&:class)
  end

  def test_assigning_the_value_replaces_it_quietly_with_the_cursor_at_the_end
    input = Thaum::TextInput.new(value: "abc", max_length: 2, accept: /\d/)
    emitted = recording(input)
    redraws = 0
    input.define_singleton_method(:request_redraw) { redraws += 1 }
    input.value = "xyz"

    assert_equal "xyz", input.value, "like new(value:), the guards don't apply"
    assert_equal 3, input.cursor
    assert_empty emitted
    assert_equal 1, redraws
  end

  def test_assigned_value_is_a_copy
    text = +"ab"
    input = Thaum::TextInput.new
    input.value = text
    text << "c"

    assert_equal "ab", input.value
  end

  def test_clear_does_not_emit
    input = Thaum::TextInput.new(value: "a")
    emitted = recording(input)
    input.clear

    assert_empty emitted
  end

  class ChangeRecordingApp
    include Thaum::App

    attr_reader :changes, :input

    def initialize
      @input   = Thaum::TextInput.new
      @changes = []
    end

    def on_mount = focus(@input)
    def on_event(event) = (@changes << event.value if event.is_a?(Thaum::TextInput::ChangedEvent))
    def partition = vertical { region(height: :fill) { @input } }
  end

  def test_changes_bubble_to_the_app
    Thaum::Test::Harness.run(ChangeRecordingApp.new, cols: 20, rows: 3) do |h|
      h.type("hi").key(:backspace).paste("ey")

      assert_equal %w[h hi h hey], h.app.changes
    end
  end

  class PlainApp
    include Thaum::App

    def initialize = @input = Thaum::TextInput.new
    def on_mount = focus(@input)
    def partition = vertical { region(height: :fill) { @input } }
  end

  def test_an_app_without_on_event_ignores_changes_quietly
    _, err = capture_io do
      Thaum::Test::Harness.run(PlainApp.new, cols: 20, rows: 3) do |h|
        h.type("hi").key(:backspace).paste("ey")
      end
    end

    assert_empty err
  end

  def test_an_app_without_on_event_still_warns_about_other_events
    _, err = capture_io do
      Thaum::Test::Harness.run(PlainApp.new, cols: 20, rows: 3) do |h|
        h.type("hi").key(:enter)
      end
    end

    assert_equal 1, err.scan("unhandled event").length
    assert_match(/SubmittedEvent/, err)
  end

  class CheckboxApp
    include Thaum::App

    def initialize = @box = Thaum::Checkbox.new(label: "ok")
    def on_mount = focus(@box)
    def partition = vertical { region(height: :fill) { @box } }
  end

  # The exemption is TextInput's alone: a Checkbox toggle still warns.
  def test_an_app_without_on_event_still_warns_about_a_checkbox_change
    _, err = capture_io do
      Thaum::Test::Harness.run(CheckboxApp.new, cols: 20, rows: 3) { |h| h.key(:enter) }
    end

    assert_match(/unhandled event: Thaum::Checkbox::ChangedEvent/, err)
  end
end
