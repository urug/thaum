# frozen_string_literal: true

require "test_helper"

# Control characters never reach the buffer (and so never reach the terminal):
# C0 and DEL become their visible Control Pictures glyph (U+2400 block), C1
# becomes U+FFFD. Each placeholder is one column wide.
class TestCanvasControlChars < Minitest::Test
  def setup
    @buf = Thaum::Rendering::Buffer.new(width: 10, height: 2)
    @canvas = Thaum::Rendering::Canvas.new(buffer: @buf, rect: Thaum::Rect.new(x: 0, y: 0, width: 10, height: 2))
  end

  def chars(y: 0) = (0...@buf.width).map { |x| @buf.cell(x: x, y: y).char }

  def test_escape_is_replaced_with_a_visible_placeholder
    @canvas.text(content: "a\e[2Jb")
    assert_equal ["a", "␛", "[", "2", "J", "b"], chars.first(6)
  end

  def test_tab_newline_cr_bell_and_del
    @canvas.text(content: "\t\n\r\a\x7F")
    assert_equal ["␉", "␊", "␍", "␇", "␡"], chars.first(5)
  end

  def test_c1_control_is_replaced
    @canvas.text(content: "a\u009Bb")
    assert_equal ["a", "�", "b"], chars.first(3)
  end

  def test_styled_runs_are_sanitized
    @canvas.text(content: [["\e", nil], ["x", nil]])
    assert_equal ["␛", "x"], chars.first(2)
  end

  def test_fill_char_is_sanitized
    @canvas.fill(char: "\e", width: 2, height: 1)
    assert_equal ["␛", "␛", " "], chars.first(3)
  end

  def test_measure_counts_placeholders
    assert_equal 3, @canvas.measure(content: "a\eb")[:width]
  end

  def test_wrapped_text_still_breaks_on_newlines
    @canvas.text(content: "ab\ncd", wrap: :word)
    assert_equal ["a", "b", " "], chars(y: 0).first(3)
    assert_equal ["c", "d", " "], chars(y: 1).first(3)
  end
end
