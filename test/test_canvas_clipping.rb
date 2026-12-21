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

  # A wide glyph that doesn't fit at the right edge ends the line for every
  # run after it too, as it does in plain text: later text must not slide
  # into the column it left.
  def test_styled_runs_stop_at_a_wide_glyph_that_does_not_fit
    @canvas.text(content: [["日x", nil], ["日", nil], ["z", nil]])
    assert_equal(["日", "", "x", " "], (4..7).map { |x| @buf.cell(x: x, y: 1).char })
  end

  def rect(x, y, width, height) = Thaum::Rect.new(x: x, y: y, width: width, height: height)

  def test_bottom_past_the_height_is_the_whole_canvas
    assert_equal rect(4, 1, 4, 3), @canvas.bottom(5).rect

    @canvas.bottom(5).fill(char: "#")
    assert_equal "            ", chars(y: 0)
    assert_equal "    ####    ", chars(y: 1)
  end

  def test_right_past_the_width_is_the_whole_canvas
    assert_equal rect(4, 1, 4, 3), @canvas.right(6).rect

    @canvas.right(6).fill(char: "#")
    assert_equal "    ####    ", chars(y: 1)
  end

  def test_negative_edge_sizes_are_empty
    assert_equal rect(4, 1, 4, 0), @canvas.top(-1).rect
    assert_equal rect(4, 4, 4, 0), @canvas.bottom(-1).rect
    assert_equal rect(4, 1, 0, 3), @canvas.left(-1).rect
    assert_equal rect(8, 1, 0, 3), @canvas.right(-1).rect
  end

  def test_inset_wider_than_the_canvas_is_empty
    assert_equal [0, 0], @canvas.inset(2).rect.to_h.values_at(:width, :height)
    assert_equal [0, 0], @canvas.inset(left: 3, right: 3, top: 2, bottom: 2).rect.to_h.values_at(:width, :height)
  end

  def test_border_on_a_one_cell_canvas_gives_an_empty_inner_canvas
    tiny = Thaum::Rendering::Canvas.new(buffer: @buf, rect: rect(0, 0, 1, 1))
    assert_equal [0, 0], tiny.border.rect.to_h.values_at(:width, :height)
  end
end
