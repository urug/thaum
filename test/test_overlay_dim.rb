# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# backdrop(style: :dim) shows the layer below with its cells dimmed; the
# default, style: nil, leaves them untouched. Each overlay dims what is
# below it before it draws, so an overlay's own content is never dimmed by
# its backdrop, and an overlay above dims the ones below it.
class TestOverlayDim < Minitest::Test
  class Fill
    include Thaum::Sigil

    def initialize(char) = (@char = char)
    def focusable? = false
    def render(canvas:, theme:) = canvas.fill(char: @char, fg: theme.fg)
  end

  class FillApp
    include Thaum::App

    def partition = vertical { region(height: :fill) { Fill.new(".") } }
  end

  # Row 0 is backdrop with `top`, row 1 holds `content`, row 2 and below
  # are backdrop with `rest`.
  class Strip
    include Thaum::Overlay

    def initialize(content, top: {}, rest: {})
      @content = content
      @top = top
      @rest = rest
    end

    def takes_keyboard? = false

    def partition
      content = @content
      vertical do
        backdrop(height: 1, **@top)
        region(height: 1) { content }
        backdrop(height: :fill, **@rest)
      end
    end
  end

  class Centered
    include Thaum::Overlay

    def initialize(**options) = (@options = options)
    def takes_keyboard? = false
    def partition = centered(width: 2, height: 1, **@options) { Fill.new("C") }
  end

  # Places "B" with `helper` (below, above or beside) next to `anchor`.
  class NextTo
    include Thaum::Overlay

    def initialize(helper, anchor, **options)
      @helper = helper
      @anchor = anchor
      @options = options
    end

    def takes_keyboard? = false
    def partition = send(@helper, @anchor, width: 2, height: 1, **@options) { Fill.new("B") }
  end

  class AnchorApp
    include Thaum::App

    attr_reader :anchor

    def initialize = (@anchor = Fill.new("a"))

    def partition
      anchor = @anchor
      vertical do
        region(height: 1) { anchor }
        region(height: :fill) { Fill.new(".") }
      end
    end
  end

  def harness(app = FillApp.new, &) = Thaum::Test::Harness.run(app, cols: 4, rows: 4, &)

  # One string per row: "d" for a dimmed cell, "." for one that is not.
  def dim_map(h)
    buffer = h.buffer
    (0...buffer.height).map do |y|
      (0...buffer.width).map { |x| buffer.cell(x:, y:).style.dim ? "d" : "." }.join
    end
  end

  def summon_and_tick(h, overlay)
    h.app.summon(overlay)
    h.tick
  end

  def test_a_dim_backdrop_dims_the_layer_below_and_keeps_its_characters
    harness do |h|
      summon_and_tick(h, Strip.new(Fill.new("x"), top: { style: :dim }, rest: { style: :dim }))

      assert_equal %w[dddd .... dddd dddd], dim_map(h)
      assert_equal %w[.... xxxx .... ....], h.text.lines.map(&:chomp)
    end
  end

  def test_a_backdrop_without_style_leaves_the_layer_below_untouched
    harness do |h|
      summon_and_tick(h, Strip.new(Fill.new("x"), top: { style: :dim }))

      assert_equal %w[dddd .... .... ....], dim_map(h)
    end
  end

  def test_an_empty_region_is_never_dimmed
    harness do |h|
      summon_and_tick(h, Strip.new(nil, top: { style: :dim }, rest: { style: :dim }))

      assert_equal %w[dddd .... dddd dddd], dim_map(h)
    end
  end

  def test_an_overlay_above_dims_the_overlay_below
    harness do |h|
      summon_and_tick(h, Strip.new(Fill.new("x")))
      summon_and_tick(h, Centered.new(style: :dim))

      assert_equal %w[dddd d..d dddd dddd], dim_map(h)
      assert_equal %w[.... xCCx .... ....], h.text.lines.map(&:chomp)
    end
  end

  def test_centered_passes_style_to_every_backdrop
    harness do |h|
      summon_and_tick(h, Centered.new(style: :dim, press: :dismiss))

      assert_equal %w[dddd d..d dddd dddd], dim_map(h)
    end
  end

  def test_below_passes_style_to_every_backdrop
    harness(AnchorApp.new) do |h|
      summon_and_tick(h, NextTo.new(:below, h.app.anchor, style: :dim))

      assert_equal %w[dddd ..dd dddd dddd], dim_map(h)
    end
  end

  def test_above_passes_style_to_every_backdrop
    harness(AnchorApp.new) do |h|
      summon_and_tick(h, NextTo.new(:above, Thaum::Rect.new(x: 1, y: 3, width: 1, height: 1), style: :dim))

      assert_equal %w[dddd dddd d..d dddd], dim_map(h)
    end
  end

  def test_beside_passes_style_to_every_backdrop
    harness(AnchorApp.new) do |h|
      summon_and_tick(h, NextTo.new(:beside, Thaum::Rect.new(x: 0, y: 1, width: 1, height: 1), style: :dim))

      assert_equal %w[dddd d..d dddd dddd], dim_map(h)
    end
  end

  def test_dimming_ends_with_the_overlay
    harness do |h|
      overlay = Strip.new(Fill.new("x"), top: { style: :dim })
      summon_and_tick(h, overlay)
      overlay.dismiss
      h.tick

      assert_equal %w[.... .... .... ....], dim_map(h)
    end
  end

  class WideApp
    include Thaum::App

    def partition = vertical { region(height: :fill) { Wide.new } }
  end

  # Draws a wide glyph across columns 1 and 2 of row 0.
  class Wide
    include Thaum::Sigil

    def focusable? = false
    def render(canvas:, theme:) = canvas.text(content: ".世.", fg: theme.fg)
  end

  # Columns 0 and 1 are a dim backdrop; the rest is left empty.
  class LeftDim
    include Thaum::Overlay

    def takes_keyboard? = false

    def partition
      horizontal do
        backdrop(width: 2, style: :dim)
        region(width: :fill) { nil }
      end
    end
  end

  # A terminal draws a wide glyph in its left cell's style, so half of one
  # cannot be dimmed: a glyph across the backdrop's edge is dimmed whole.
  def test_a_wide_glyph_across_a_dim_backdrops_edge_is_dimmed_whole
    harness(WideApp.new) do |h|
      summon_and_tick(h, LeftDim.new)

      assert_equal ".世.", h.text.lines.first.chomp.strip
      assert_equal %w[ddd. dd.. dd.. dd..], dim_map(h)
    end
  end

  def test_an_unknown_style_raises
    harness do |h|
      error = assert_raises(Thaum::LayoutError) do
        h.app.summon(Strip.new(nil, top: { style: :blur }))
      end

      assert_equal "backdrop(style: :blur) is not supported; use :dim or nil", error.message
    end
  end

  def test_style_does_not_change_what_a_press_does
    harness do |h|
      overlay = Strip.new(nil, top: { style: :dim, press: :dismiss })
      summon_and_tick(h, overlay)
      h.mouse(action: :press, button: :left, x: 0, y: 0)

      refute h.app.thaum_overlays.include?(overlay)
    end
  end
end
