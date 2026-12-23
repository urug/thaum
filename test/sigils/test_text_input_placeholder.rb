# frozen_string_literal: true

require "test_helper"
require "thaum/minitest"

class TestTextInputPlaceholder < Minitest::Test
  WIDTH = 12

  def theme = Thaum::Themes[:catppuccin_mocha]

  # Renders +input+ into a fresh one-row buffer; returns [buffer, cursor_x],
  # cursor_x nil unless +focused+.
  def render(input, focused: false, width: WIDTH)
    buffer = Thaum::Rendering::Buffer.new(width: width, height: 1)
    canvas = Thaum::Rendering::Canvas.new(buffer: buffer, rect: Thaum::Rect.new(x: 0, y: 0, width: width, height: 1))
    input.singleton_class.remove_method(:focused?) if input.singleton_methods.include?(:focused?)
    input.define_singleton_method(:focused?) { focused }
    input.render(canvas: canvas, theme: theme)
    [buffer, buffer.cursor&.first]
  end

  def test_placeholder_shows_in_muted_color_when_empty
    buffer, = render(Thaum::TextInput.new(placeholder: "Search"))

    assert_equal "Search", buffer.row_text(y: 0).rstrip
    assert_equal theme.muted_fg, buffer.cell(x: 0, y: 0).style.fg
    assert_equal theme.input_bg, buffer.cell(x: 0, y: 0).style.bg
    assert_snapshot(actual: buffer.to_ansi_snapshot, name: "text_input/placeholder")
  end

  def test_placeholder_is_never_part_of_the_value
    input = Thaum::TextInput.new(placeholder: "Search")

    assert_equal "", input.value
    assert_equal 0, input.cursor
  end

  def test_value_replaces_the_placeholder
    buffer, = render(Thaum::TextInput.new(value: "ab", placeholder: "Search"))

    assert_equal "ab", buffer.row_text(y: 0).rstrip
    assert_equal theme.fg, buffer.cell(x: 0, y: 0).style.fg
  end

  def test_placeholder_returns_once_the_value_is_deleted
    input = Thaum::TextInput.new(value: "a", placeholder: "Search")
    input.on_key(Thaum::KeyEvent.new(key: :backspace))
    buffer, = render(input)

    assert_equal "Search", buffer.row_text(y: 0).rstrip
  end

  def test_focused_cursor_sits_at_the_start_of_the_placeholder
    _, cursor_x = render(Thaum::TextInput.new(placeholder: "Search"), focused: true)

    assert_equal 0, cursor_x
  end

  def test_wide_placeholder_is_cut_at_the_field_width_in_columns
    # 7 CJK glyphs are 14 columns; a 12-column field shows the first 6 whole.
    buffer, = render(Thaum::TextInput.new(placeholder: "検索語を入力して"))

    assert_equal "検索語を入力", buffer.row_text(y: 0).delete(" ").delete(Thaum::Rendering::Glyphs::CONTINUATION)
  end

  def test_placeholder_is_readable_and_assignable
    input = Thaum::TextInput.new(placeholder: "Search")
    input.placeholder = "Find"
    buffer, = render(input)

    assert_equal "Find", input.placeholder
    assert_equal "Find", buffer.row_text(y: 0).rstrip
  end
end
