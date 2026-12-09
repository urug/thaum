# frozen_string_literal: true

require "test_helper"

# Text is laid out per grapheme cluster, not per codepoint: one cluster is one
# glyph, occupying one cell (plus a "" continuation if it is wide).
class TestCanvasGraphemes < Minitest::Test
  E_ACUTE = "e\u0301" # e + COMBINING ACUTE ACCENT
  FAMILY  = "\u{1F468 200D 1F469 200D 1F467}" # ZWJ sequence: one glyph, 5 codepoints

  def setup
    @buf = Thaum::Rendering::Buffer.new(width: 10, height: 2)
    @canvas = Thaum::Rendering::Canvas.new(buffer: @buf, rect: Thaum::Rect.new(x: 0, y: 0, width: 10, height: 2))
  end

  def chars(y: 0) = (0...@buf.width).map { |x| @buf.cell(x: x, y: y).char }

  def test_combining_mark_stays_with_its_base
    @canvas.text(content: "#{E_ACUTE}x")
    assert_equal [E_ACUTE, "x", " "], chars.first(3)
  end

  def test_zwj_sequence_is_one_wide_glyph
    @canvas.text(content: "#{FAMILY}x")
    assert_equal [FAMILY, "", "x", " "], chars.first(4)
  end

  def test_styled_runs_iterate_clusters
    @canvas.text(content: [[E_ACUTE, nil], [FAMILY, nil], ["x", nil]])
    assert_equal [E_ACUTE, FAMILY, "", "x"], chars.first(4)
  end

  def test_measure_counts_clusters
    assert_equal 1, @canvas.measure(content: E_ACUTE)[:width]
    assert_equal 2, @canvas.measure(content: FAMILY)[:width]
  end

  def test_right_align_uses_cluster_width
    @canvas.text(content: "#{FAMILY}#{E_ACUTE}", align: :right)
    assert_equal [FAMILY, "", E_ACUTE], chars.last(3)
  end

  def test_leading_lone_combining_mark_is_dropped
    @canvas.text(content: "\u0301ab")
    assert_equal ["a", "b", " "], chars.first(3)
  end
end
