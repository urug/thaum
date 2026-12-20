# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# A covered layer remembers the Sigil to focus when it gets the keyboard
# back. A repartition that removes that Sigil repairs the memory as it
# repairs live focus, from the layer's own tree, without callbacks: the
# Sigil after it, a node's claim, or the same slot.
class TestOverlayRememberedFocus < Minitest::Test
  class Field
    include Thaum::Sigil

    def initialize(name, log)
      @name = name
      @log = log
    end

    def inspect = "#<Field #{@name}>"
    def focusable? = true
    def on_focus = @log << [:focus, @name]
    def on_blur = @log << [:blur, @name]
    def render(canvas:, theme:); end
  end

  module Rows
    attr_accessor :items

    def partition
      list = items
      vertical do
        list.each { |item| region(height: 1) { item } }
        region(height: :fill) { nil }
      end
    end
  end

  class RowsApp
    include Thaum::App
    include Rows

    attr_reader :log

    def initialize = @log = []
  end

  class RowsOverlay
    include Thaum::Overlay
    include Rows

    def initialize(*items) = @items = items
  end

  # Claims focus for its own Sigil in place of any Sigil it is asked about,
  # as a Codex does for a Sigil on a page it has turned away from.
  class Claimer
    include Thaum::Octagram

    attr_reader :mine

    def initialize(mine) = @mine = mine
    def partition = vertical { region(height: :fill) { mine } }
    def thaum_claim_focus(_lost) = mine
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 8, &)
  def field(app, name) = Field.new(name, app.log)

  def test_the_app_remembers_the_sigil_after_one_a_repartition_removed_while_covered
    app = RowsApp.new
    a, b, c = %i[a b c].map { |n| field(app, n) }
    app.items = [a, b, c]
    harness(app) do |h|
      h.key(:tab)
      overlay = RowsOverlay.new(field(app, :x))
      app.summon(overlay)
      app.items = [a, c]
      app.log.clear
      app.repartition

      assert_empty app.log
      overlay.dismiss

      assert_same c, h.focused
      assert_equal [%i[blur x], %i[focus c]], app.log
    end
  end

  def test_a_covered_overlay_remembers_the_sigil_after_one_its_repartition_removed
    app = RowsApp.new
    app.items = [field(app, :a)]
    harness(app) do |h|
      x, y, z = %i[x y z].map { |n| field(app, n) }
      below = RowsOverlay.new(x, y, z)
      app.summon(below)
      h.key(:tab)
      above = RowsOverlay.new(field(app, :p))
      app.summon(above)
      below.items = [x, z]
      below.repartition
      above.dismiss

      assert_same z, h.focused
    end
  end

  def test_a_covered_layer_rebuilt_in_the_same_shape_remembers_the_same_slot
    app = RowsApp.new
    app.items = [field(app, :a), field(app, :b)]
    harness(app) do |h|
      h.key(:tab)
      overlay = RowsOverlay.new(field(app, :x))
      app.summon(overlay)
      b2 = field(app, :b2)
      app.items = [field(app, :a2), b2]
      app.repartition
      overlay.dismiss

      assert_same b2, h.focused
    end
  end

  def test_a_covered_overlay_rebuilt_in_the_same_shape_remembers_the_same_slot
    app = RowsApp.new
    app.items = [field(app, :a)]
    harness(app) do |h|
      below = RowsOverlay.new(field(app, :x), field(app, :y))
      app.summon(below)
      h.key(:tab)
      above = RowsOverlay.new(field(app, :p))
      app.summon(above)
      y2 = field(app, :y2)
      below.items = [field(app, :x2), y2]
      below.repartition
      above.dismiss

      assert_same y2, h.focused
    end
  end

  def test_a_node_in_the_covered_layer_can_claim_its_remembered_focus
    app = RowsApp.new
    a, b, c = %i[a b c].map { |n| field(app, n) }
    claimer = Claimer.new(field(app, :mine))
    app.items = [a, b, c, claimer]
    harness(app) do |h|
      h.key(:tab)
      overlay = RowsOverlay.new(field(app, :x))
      app.summon(overlay)
      app.items = [a, c, claimer]
      app.repartition
      overlay.dismiss

      assert_same claimer.mine, h.focused
    end
  end

  def test_a_remembered_sigil_the_repartition_keeps_is_still_remembered
    app = RowsApp.new
    a, b, c = %i[a b c].map { |n| field(app, n) }
    app.items = [a, b, c]
    harness(app) do |h|
      h.key(:tab)
      overlay = RowsOverlay.new(field(app, :x))
      app.summon(overlay)
      app.items = [b, c]
      app.repartition
      overlay.dismiss

      assert_same b, h.focused
    end
  end
end
