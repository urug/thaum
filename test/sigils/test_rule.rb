# frozen_string_literal: true

require "test_helper"
require "thaum/minitest"
require "stringio"

class TestRuleWidget < Minitest::Test
  def theme = Thaum::Themes::DEFAULT

  def render(rule, w: 10, h: 1, with: theme)
    buf = Thaum::Rendering::Buffer.new(width: w, height: h)
    rect = Thaum::Rect.new(x: 0, y: 0, width: w, height: h)
    rule.render(canvas: Thaum::Rendering::Canvas.new(buffer: buf, rect: rect), theme: with)
    buf
  end

  def rows(buf) = (0...buf.height).map { |y| buf.row_text(y: y) }

  def test_draws_a_light_line_across_in_the_border_color
    buf = render(Thaum::Rule.new)

    assert_equal "─" * 10, buf.row_text(y: 0)
    styles = (0...10).map { |x| buf.cell(x: x, y: 0).style }
    assert(styles.all? { |st| st.fg == theme.border && st.bg == theme.bg })
  end

  def test_line_sits_on_the_middle_row
    assert_equal ["   ", "───", "   "], rows(render(Thaum::Rule.new, w: 3, h: 3))
  end

  def test_style_picks_the_canvas_border_line
    { heavy: "━", double: "═", dashed: "╌", dotted: "┈", ascii: "-", rounded: "─" }.each do |style, glyph|
      assert_equal glyph * 3, render(Thaum::Rule.new(style: style), w: 3).row_text(y: 0), style.inspect
    end
  end

  # :single and :thick are Canvas's deprecated 0.2 names: a new Sigil
  # takes only the current ones.
  def test_unknown_or_deprecated_style_raises
    %i[bold single thick].each do |style|
      error = assert_raises(ArgumentError) { Thaum::Rule.new(style: style) }
      assert_equal "Rule style: must be one of :light, :rounded, :double, :heavy, :dashed, :dotted, :ascii, " \
                   "got #{style.inspect}", error.message
    end
  end

  def test_title_is_centered_on_the_line_in_fg
    buf = render(Thaum::Rule.new(title: "Hi"), w: 12)

    assert_equal "──── Hi ────", buf.row_text(y: 0)
    assert_equal theme.fg, buf.cell(x: 5, y: 0).style.fg
  end

  # One line glyph stays before a left title and after a right one.
  def test_align_puts_the_title_at_either_end
    assert_equal "─ Hi ───────", render(Thaum::Rule.new(title: "Hi", align: :left), w: 12).row_text(y: 0)
    assert_equal "─────── Hi ─", render(Thaum::Rule.new(title: "Hi", align: :right), w: 12).row_text(y: 0)
  end

  def test_unknown_align_raises
    error = assert_raises(ArgumentError) { Thaum::Rule.new(align: :middle) }
    assert_match(/\ARule align: must be :left, :center or :right, got :middle/, error.message)
  end

  # Buffer#set merges box glyphs: drawn straight onto the line, this │
  # would become ┼.
  def test_box_glyph_in_the_title_is_not_merged_into_the_line
    assert_equal "──── a│b ────", render(Thaum::Rule.new(title: "a│b"), w: 13).row_text(y: 0)
  end

  # Wide glyphs count two columns each.
  def test_title_is_measured_in_display_columns
    assert_equal "─── 日本 ───", render(Thaum::Rule.new(title: "日本"), w: 12).row_text(y: 0)
  end

  # Clipped on the right, inside the end glyphs, as Panel clips its title.
  def test_title_wider_than_the_rule_is_clipped
    assert_equal "─ Hello─", render(Thaum::Rule.new(title: "Hello there"), w: 8).row_text(y: 0)
  end

  # A :fill region that ran out of room still renders, with no rows.
  def test_titled_rule_with_no_rows_draws_nothing
    assert_equal 0, render(Thaum::Rule.new(title: "x"), h: 0).height
  end

  def test_vertical_draws_down_the_middle_column
    buf = render(Thaum::Rule.new(vertical: true, style: :heavy), w: 3, h: 2)
    assert_equal [" ┃ ", " ┃ "], rows(buf)
  end

  # A title would have to run down the line a glyph per row.
  def test_vertical_with_a_title_raises
    error = assert_raises(ArgumentError) { Thaum::Rule.new(vertical: true, title: "x") }
    assert_match(/\ARule title: is for a horizontal Rule/, error.message)
  end

  def test_fg_takes_a_theme_token
    buf = render(Thaum::Rule.new(fg: :accent))
    assert_equal theme.accent, buf.cell(x: 0, y: 0).style.fg
  end

  # Resolved at render, so a theme switched at runtime takes effect.
  def test_fg_follows_the_theme
    other = Thaum::Themes::NORD
    assert_equal other.border, render(Thaum::Rule.new, with: other).cell(x: 0, y: 0).style.fg
  end

  def test_unknown_fg_token_raises_at_construction
    error = assert_raises(ArgumentError) { Thaum::Rule.new(fg: :red) }
    assert_match(/\ARule fg: must be a Theme token/, error.message)
  end

  def test_not_focusable
    refute Thaum::Rule.new.focusable?
  end

  # As Panel draws nothing for an empty title, not a two-space gap.
  def test_empty_title_draws_the_plain_line
    assert_equal "─" * 10, render(Thaum::Rule.new(title: "")).row_text(y: 0)
  end

  def test_title_assignment_requests_render
    rule = Thaum::Rule.new
    rerendered = false
    rule.define_singleton_method(:request_render) { rerendered = true }
    rule.title = "Logs"

    assert rerendered
    assert_equal "─── Logs ───", render(rule, w: 12).row_text(y: 0)
  end

  def test_title_assignment_on_a_vertical_rule_raises
    assert_raises(ArgumentError) { Thaum::Rule.new(vertical: true).title = "x" }
  end

  # ----- Snapshots -----------------------------------------------------

  def test_snapshots
    {
      "plain" => Thaum::Rule.new,
      "titled" => Thaum::Rule.new(title: "Options", style: :double),
      "left" => Thaum::Rule.new(title: "Logs", align: :left, style: :dashed),
      "right" => Thaum::Rule.new(title: "Logs", align: :right, style: :heavy)
    }.each { |name, rule| assert_snapshot(actual: render(rule, w: 16).to_ansi_snapshot, name: "rule/#{name}") }
    assert_snapshot(actual: render(Thaum::Rule.new(vertical: true), w: 3, h: 3).to_ansi_snapshot, name: "rule/vertical")
  end

  # At 16 colors the line and title take the nearest named colors; at none,
  # the glyphs alone.
  def test_snapshots_low_color
    %i[ansi none].each do |capability|
      buf = render(Thaum::Rule.new(title: "Options"), w: 16)
      out = StringIO.new
      Thaum::Rendering::Renderer.new(output: out, capability: capability).render(buf)
      assert_snapshot(actual: out.string, name: "rule/titled_#{capability}")
    end
  end

  def test_content_size_is_one_row_or_one_column
    assert_equal({ width: nil, height: 1 }, Thaum::Rule.new(title: "Logs").content_size(width: 80, height: 24))
    assert_equal({ width: 1, height: nil }, Thaum::Rule.new(vertical: true).content_size(width: 80, height: 24))
  end
end
