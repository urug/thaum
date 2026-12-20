# frozen_string_literal: true

require "test_helper"

# Buffer#restyle changes the style of the cells in a rect and keeps their
# characters. A wide glyph's two cells always share a style: restyling
# either half restyles both, since the terminal draws the glyph in the
# style of its left cell.
class TestBufferRestyle < Minitest::Test
  Style = Thaum::Rendering::Style

  def buffer(width: 6, height: 2) = Thaum::Rendering::Buffer.new(width:, height:)
  def rect(x, y, width, height) = Thaum::Rect.new(x:, y:, width:, height:)
  def dim(buf, area) = buf.restyle(area) { |style| style.with(dim: true) }
  def dims(buf, y: 0) = (0...buf.width).map { |x| buf.cell(x:, y:).style.dim }

  def test_restyles_the_cells_in_the_rect_and_keeps_their_characters
    buf = buffer
    buf.set(x: 1, y: 0, char: "a", style: Style.new(fg: :red))
    buf.set(x: 2, y: 0, char: "b")
    dim(buf, rect(1, 0, 2, 1))

    assert_equal [false, true, true, false, false, false], dims(buf)
    assert_equal [false] * 6, dims(buf, y: 1)
    assert_equal " ab   ", buf.row_text(y: 0)
    assert_equal Style.new(fg: :red, dim: true), buf.cell(x: 1, y: 0).style
  end

  def test_a_rect_past_the_top_left_is_clipped_to_the_buffer
    buf = buffer(height: 3)
    dim(buf, rect(-2, -1, 4, 2))

    assert_equal [true, true, false, false, false, false], dims(buf)
    assert_equal [false] * 6, dims(buf, y: 1)
    assert_equal [false] * 6, dims(buf, y: 2)
  end

  def test_a_rect_past_the_bottom_right_is_clipped_to_the_buffer
    buf = buffer(height: 3)
    dim(buf, rect(4, 2, 5, 4))

    assert_equal [false] * 6, dims(buf)
    assert_equal [false] * 6, dims(buf, y: 1)
    assert_equal [false, false, false, false, true, true], dims(buf, y: 2)
  end

  def test_restyling_a_wide_glyphs_left_half_restyles_its_right_half
    buf = buffer
    buf.set(x: 2, y: 0, char: "世")
    dim(buf, rect(0, 0, 3, 1))

    assert_equal [true, true, true, true, false, false], dims(buf)
    assert_equal "  世  ", buf.row_text(y: 0)
  end

  def test_restyling_a_wide_glyphs_right_half_restyles_its_left_half
    buf = buffer
    buf.set(x: 2, y: 0, char: "世")
    dim(buf, rect(3, 0, 3, 1))

    assert_equal [false, false, true, true, true, true], dims(buf)
  end

  def test_restyling_both_halves_restyles_each_once
    buf = buffer
    buf.set(x: 2, y: 0, char: "世")
    seen = []
    buf.restyle(rect(0, 0, 6, 1)) { |style| seen << style }

    assert_equal 5, seen.size
  end
end
