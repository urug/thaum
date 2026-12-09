# frozen_string_literal: true

require "test_helper"

# Every Canvas write is clipped to the canvas rect, not just to the buffer, so
# a sigil cannot paint over its neighbours.
class TestCanvasClipping < Minitest::Test
  def setup
    @buf = Thaum::Rendering::Buffer.new(width: 12, height: 5)
    @canvas = Thaum::Rendering::Canvas.new(buffer: @buf, rect: Thaum::Rect.new(x: 4, y: 1, width: 4, height: 3))
  end

  def chars(y:) = (0...@buf.width).map { |x| @buf.cell(x: x, y: y).char }.join

  def test_fill_clips_overrun_to_the_right_and_below
    @canvas.fill(char: "X", x: 2, y: 1, width: 10, height: 10)
    assert_equal "            ", chars(y: 1)
    assert_equal "      XX    ", chars(y: 2)
    assert_equal "      XX    ", chars(y: 3)
    assert_equal "            ", chars(y: 4)
  end

  def test_fill_clips_negative_origin
    @canvas.fill(char: "X", x: -2, y: -1, width: 4, height: 2)
    assert_equal "            ", chars(y: 0)
    assert_equal "    XX      ", chars(y: 1)
    assert_equal "            ", chars(y: 2)
  end

  def test_text_clips_negative_x
    @canvas.text(content: "abcd", x: -2)
    assert_equal "    cd      ", chars(y: 1)
  end

  def test_text_ignores_negative_y
    @canvas.text(content: "ab", y: -1)
    assert_equal "            ", chars(y: 0)
    assert_equal "            ", chars(y: 1)
  end

  def test_wrapped_text_starting_above_shows_only_visible_lines
    @canvas.text(content: "aa bb cc", y: -1, wrap: :word, x: 0)
    assert_equal "            ", chars(y: 0)
    assert_equal "    bb      ", chars(y: 1)
    assert_equal "    cc      ", chars(y: 2)
  end

  def test_wide_char_straddling_left_edge_is_dropped
    @canvas.text(content: "日x", x: -1)
    assert_equal " ", @buf.cell(x: 3, y: 1).char
    assert_equal " ", @buf.cell(x: 4, y: 1).char
    assert_equal "x", @buf.cell(x: 5, y: 1).char
  end

  def test_styled_runs_clip_negative_x_and_y
    @canvas.text(content: [["abcd", nil]], x: -2)
    @canvas.text(content: [["zz", nil]], y: -1)
    assert_equal "            ", chars(y: 0)
    assert_equal "    cd      ", chars(y: 1)
  end
end
