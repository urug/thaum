# frozen_string_literal: true

require "test_helper"

# A wide (2-column) glyph occupies its own cell plus a "" continuation cell to
# its right. Overwriting either half must blank the other, or the terminal
# draws a 2-column glyph into a 1-column slot and shifts the rest of the row.
class TestCanvasWideChars < Minitest::Test
  def setup
    @buf = Thaum::Rendering::Buffer.new(width: 10, height: 2)
    @canvas = Thaum::Rendering::Canvas.new(buffer: @buf, rect: Thaum::Rect.new(x: 0, y: 0, width: 10, height: 2))
  end

  def chars(y: 0) = (0...@buf.width).map { |x| @buf.cell(x: x, y: y).char }

  def test_narrow_over_right_half_blanks_left_half
    @canvas.text(content: "日")
    @canvas.text(content: "x", x: 1)
    assert_equal [" ", "x", " "], chars.first(3)
  end

  def test_narrow_over_left_half_blanks_continuation
    @canvas.text(content: "日")
    @canvas.text(content: "x")
    assert_equal ["x", " ", " "], chars.first(3)
  end

  def test_wide_straddling_two_wide_chars_blanks_both_orphans
    @canvas.text(content: "日本")
    @canvas.text(content: "中", x: 1)
    assert_equal [" ", "中", "", " ", " "], chars.first(5)
  end

  def test_fill_over_right_half_blanks_left_half
    @canvas.text(content: "日")
    @canvas.fill(char: "-", x: 1, width: 1, height: 1)
    assert_equal [" ", "-", " "], chars.first(3)
  end

  def test_rewriting_same_wide_text_is_stable
    2.times { @canvas.text(content: "日本") }
    assert_equal ["日", "", "本", "", " "], chars.first(5)
  end

  def test_buffer_set_owns_the_continuation_cell
    @buf.set(x: 3, y: 0, char: "日")
    assert_equal "日", @buf.cell(x: 3, y: 0).char
    assert_equal "", @buf.cell(x: 4, y: 0).char
  end

  def test_blanking_keeps_the_orphan_cell_style
    @canvas.text(content: "日", bg: :blue)
    @canvas.text(content: "x", x: 1)
    assert_equal :blue, @buf.cell(x: 0, y: 0).style.bg
  end
end
