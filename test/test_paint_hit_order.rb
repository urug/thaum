# frozen_string_literal: true

require "test_helper"

# Painter and HitTest must agree on which Sigil is on top where rects
# overlap: a click lands on the Sigil the user sees there. Both read
# Tree.draw_walk; these tests pin the order itself (later draws on top)
# and that every painted cell hit-tests to the Sigil that painted it.
class TestPaintHitOrder < Minitest::Test
  class Glyph
    include Thaum::Sigil

    attr_reader :char

    def initialize(char)
      @char = char
    end

    def render(canvas:, theme:)
      canvas.fill(char: @char)
    end
  end

  class Wrapper
    include Thaum::Octagram

    def initialize(child)
      @child = child
    end

    def partition
      vertical { region(height: :fill) { @child } }
    end
  end

  # Places children at hand-picked, overlapping rects. Each row is one
  # case; the second child of a row overlaps the first at x = 3..5.
  class OverlapApp
    include Thaum::App

    attr_reader :under, :over, :inner, :after, :before, :inner2

    def initialize
      @under  = Glyph.new("U")
      @over   = Glyph.new("O")
      @inner  = Glyph.new("I")
      @after  = Glyph.new("A")
      @before = Glyph.new("B")
      @inner2 = Glyph.new("J")
    end

    def partition
      # Row 0: two sibling Sigils.
      place_child(child: @under, rect: row(0, x: 0))
      place_child(child: @over,  rect: row(0, x: 3))
      # Row 1: a Sigil nested in an Octagram, then a later sibling Sigil.
      place_child(child: Wrapper.new(@inner), rect: row(1, x: 0))
      place_child(child: @after, rect: row(1, x: 3))
      # Row 2: a Sigil, then a later sibling Octagram's nested Sigil.
      place_child(child: @before, rect: row(2, x: 0))
      place_child(child: Wrapper.new(@inner2), rect: row(2, x: 3))
    end

    private

    def row(y, x:) = Thaum::Rect.new(x: x, y: y, width: 6, height: 1)
  end

  def setup
    @app = OverlapApp.new
    @app.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 10, height: 3))
    @app.thaum_wire_sigils
    @buffer = Thaum::Rendering::Buffer.new(width: 10, height: 3)
    Thaum::Runtime::Painter.paint_node(node: @app, buffer: @buffer, theme: @app.theme)
  end

  def test_later_sibling_sigil_is_painted_and_hit_on_top
    assert_on_top(@app.over, x: 4, y: 0)
    assert_on_top(@app.under, x: 1, y: 0)
  end

  def test_later_sigil_covers_sigil_nested_in_earlier_octagram
    assert_on_top(@app.after, x: 4, y: 1)
    assert_on_top(@app.inner, x: 1, y: 1)
  end

  def test_sigil_nested_in_later_octagram_covers_earlier_sigil
    assert_on_top(@app.inner2, x: 4, y: 2)
    assert_on_top(@app.before, x: 1, y: 2)
  end

  def test_every_painted_cell_hits_the_sigil_that_painted_it
    (0...3).each do |y|
      (0...9).each do |x|
        hit = Thaum::Runtime::HitTest.hit(app: @app, abs_x: x, abs_y: y)
        assert_equal @buffer.cell(x: x, y: y).char, hit&.char, "paint and hit disagree at (#{x},#{y})"
      end
    end
  end

  private

  def assert_on_top(sigil, x:, y:)
    assert_equal sigil.char, @buffer.cell(x: x, y: y).char, "painted at (#{x},#{y})"
    assert_same sigil, Thaum::Runtime::HitTest.hit(app: @app, abs_x: x, abs_y: y), "hit at (#{x},#{y})"
  end
end
