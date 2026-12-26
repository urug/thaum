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

  # Fills the first `width` cells of a row that starts "abcdefgh", so a
  # fill that wrote nothing, or wrote past its region, shows.
  def fill_seeded(char, width:)
    @canvas.text(content: "abcdefgh")
    @canvas.fill(char: char, width: width)
    chars
  end

  def test_empty_char_keeps_following_text_in_its_column
    fill_seeded("", width: 3)
    @canvas.text(content: "XYZ", x: 3)
    out = StringIO.new
    Thaum::Rendering::Renderer.new(output: out).present(@buf)
    assert_includes out.string, "\e[1;1H   XYZ"
  end

  def test_empty_char_fills_with_spaces
    assert_equal [" ", " ", " ", "d", "e"], fill_seeded("", width: 3).first(5)
  end

  def test_lone_combining_mark_fills_with_spaces
    assert_equal [" ", " ", " ", "d", "e"], fill_seeded("\u0301", width: 3).first(5)
  end

  def test_wide_char_fills_with_spaces
    assert_equal [" ", " ", " ", " ", "e", "f"], fill_seeded("あ", width: 4).first(6)
  end

  def test_more_than_one_cluster_fills_with_spaces
    assert_equal [" ", " ", " ", "d", "e"], fill_seeded("ab", width: 3).first(5)
  end

  # One column wide in all, but two clusters: a, then a zero-width space.
  def test_two_clusters_one_column_wide_fills_with_spaces
    assert_equal [" ", " ", " ", "d", "e"], fill_seeded("a\u200B", width: 3).first(5)
  end

  def test_one_column_cluster_is_kept
    assert_equal %W[e\u0301 e\u0301 c], fill_seeded("e\u0301", width: 2).first(3)
  end

  def test_one_column_non_ascii_char_is_kept
    assert_equal ["─", "─", "c"], fill_seeded("─", width: 2).first(3)
  end
end
