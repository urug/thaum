# frozen_string_literal: true

require "test_helper"

# Every cell Canvas#fill writes must hold one glyph exactly one column wide,
# or the renderer, which emits each cell's char as is, puts the rest of the
# row in the wrong columns. A char that isn't one is drawn as " ".
class TestCanvasFillChar < Minitest::Test
  def setup
    @buf = Thaum::Rendering::Buffer.new(width: 8, height: 1)
    @canvas = Thaum::Rendering::Canvas.new(buffer: @buf, rect: Thaum::Rect.new(x: 0, y: 0, width: 8, height: 1))
  end

  def chars = (0...@buf.width).map { |x| @buf.cell(x: x, y: 0).char }

  def test_empty_char_keeps_following_text_in_its_column
    @canvas.fill(char: "", width: 3)
    @canvas.text(content: "XYZ", x: 3)
    out = StringIO.new
    Thaum::Rendering::Renderer.new(output: out).render(@buf)
    assert_includes out.string, "\e[1;1H   XYZ"
  end

  def test_empty_char_fills_with_spaces
    @canvas.fill(char: "", width: 3)
    assert_equal [" ", " ", " "], chars.first(3)
  end

  def test_lone_combining_mark_fills_with_spaces
    @canvas.fill(char: "\u0301", width: 3)
    assert_equal [" ", " ", " "], chars.first(3)
  end

  def test_wide_char_fills_with_spaces
    @canvas.fill(char: "あ", width: 4)
    assert_equal [" ", " ", " ", " ", " "], chars.first(5)
  end

  def test_more_than_one_cluster_fills_with_spaces
    @canvas.fill(char: "ab", width: 3)
    assert_equal [" ", " ", " "], chars.first(3)
  end

  # One column wide in all, but two clusters: a, then a zero-width space.
  def test_two_clusters_one_column_wide_fills_with_spaces
    @canvas.fill(char: "a\u200B", width: 3)
    assert_equal [" ", " ", " "], chars.first(3)
  end

  def test_one_column_cluster_is_kept
    @canvas.fill(char: "e\u0301", width: 2)
    assert_equal ["e\u0301", "e\u0301", " "], chars.first(3)
  end

  def test_one_column_non_ascii_char_is_kept
    @canvas.fill(char: "─", width: 2)
    assert_equal ["─", "─", " "], chars.first(3)
  end
end
