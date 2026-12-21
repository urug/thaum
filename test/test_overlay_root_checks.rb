# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# The checks and repairs that run over a tree run over each root's own
# tree: focus_order validation, Panel joins, and moving focus off a Sigil
# a repartition removed. They never look across roots.
class TestOverlayRootChecks < Minitest::Test
  class RecordingSink
    attr_reader :lines

    def initialize = @lines = []
    def open = self
    def write(line) = (@lines << line) && nil
    def close = nil
  end

  class Field
    include Thaum::Sigil

    def initialize(name) = @name = name
    def inspect = "#<Field #{@name}>"
    def focusable? = true
    def render(canvas:, theme:); end
  end

  class Host
    include Thaum::App

    def initialize(&layout) = @layout = layout
    def partition = @layout ? instance_exec(&@layout) : vertical { region(height: :fill) { nil } }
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

  class HostOverlay
    include Thaum::Overlay

    attr_accessor :layout, :order

    def initialize(&layout) = @layout = layout
    def partition = instance_exec(&@layout)
    def focus_order = order&.call
  end

  def setup
    Thaum::Log.sink = (@sink = RecordingSink.new)
  end

  def teardown
    Thaum::Log.sink = nil
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 6, &)
  def warnings = @sink.lines.grep(/WARN/)
  def text(content = "") = Thaum::Text.new(content: content)
  def panel(title, join) = Thaum::Panel.new(child: text, title: title, join: join)

  # An Octagram holding two Sigils, one above the other.
  def pair(top, bottom)
    Class.new do
      include Thaum::Octagram

      define_method(:partition) { vertical { [top, bottom].each { |s| region(height: 1) { s } } } }
    end.new
  end

  def side_by_side(left, right)
    proc do
      horizontal do
        region(width: 4)     { left }
        region(width: :fill) { right }
      end
    end
  end

  def rows_of(*items)
    proc do
      vertical do
        items.each { |item| region(height: 1) { item } }
        region(height: :fill) { nil }
      end
    end
  end

  # --- focus_order ---

  # As an invalid focus_order in the App's own tree does at startup.
  def test_an_overlay_summoned_at_startup_whose_focus_order_is_invalid_raises_out_of_startup
    x = Field.new(:x)
    overlay = HostOverlay.new(&rows_of(x, Field.new(:y)))
    overlay.order = -> { [x] }
    app = Host.new(&rows_of(Field.new(:a)))
    app.define_singleton_method(:on_mount) { summon(overlay) }

    assert_raises(Thaum::FocusOrderError) { harness(app) { nil } }
  end

  def test_an_invalid_focus_order_raises_out_of_startup_after_an_overlay_that_opened
    x = Field.new(:x)
    bad = HostOverlay.new(&rows_of(x, Field.new(:y)))
    bad.order = -> { [x] }
    good = HostOverlay.new(&rows_of(Field.new(:g)))
    app = Host.new(&rows_of(Field.new(:a)))
    app.define_singleton_method(:on_mount) do
      summon(good)
      summon(bad)
    end

    assert_raises(Thaum::FocusOrderError) { harness(app) { nil } }
  end

  def test_summoning_an_overlay_whose_focus_order_is_invalid_raises_and_opens_nothing
    app = Host.new(&rows_of(a = Field.new(:a)))
    harness(app) do |h|
      x = Field.new(:x)
      overlay = HostOverlay.new(&rows_of(x, Field.new(:y)))
      overlay.order = -> { [x] }

      assert_raises(Thaum::FocusOrderError) { app.summon(overlay) }
      assert_empty app.thaum_overlays
      assert_same a, h.focused
    end
  end

  # ADR 0002: an Overlay's focus_order keeps each nested Octagram's Sigils
  # in one run, as the App's does.
  def test_summoning_an_overlay_whose_focus_order_splits_an_octagram_raises
    app = Host.new(&rows_of(Field.new(:a)))
    harness(app) do
      a1 = Field.new(:a1)
      a2 = Field.new(:a2)
      b1 = Field.new(:b1)
      overlay = HostOverlay.new(&rows_of(pair(a1, a2), b1))
      overlay.order = -> { [a1, b1, a2] }

      assert_raises(Thaum::FocusOrderError) { app.summon(overlay) }
      assert_empty app.thaum_overlays
    end
  end

  def test_a_repartition_that_breaks_an_overlays_focus_order_raises
    app = Host.new
    harness(app) do
      x = Field.new(:x)
      y = Field.new(:y)
      overlay = HostOverlay.new(&rows_of(x))
      overlay.order = -> { [x] }
      app.summon(overlay)
      overlay.layout = rows_of(x, y)

      assert_raises(Thaum::FocusOrderError) { overlay.repartition }
    end
  end

  # --- Panel joins ---

  def test_panels_joined_on_both_sides_in_an_overlay_log_nothing_and_draw_as_in_the_app
    in_app = nil
    harness(Host.new(&side_by_side(panel("L", :right), panel("R", :left)))) { |h| in_app = h.text }
    app = Host.new
    harness(app) do |h|
      app.summon(HostOverlay.new(&side_by_side(panel("L", :right), panel("R", :left))))
      h.tick

      assert_equal in_app, h.text
      assert_empty warnings
    end
  end

  def test_a_one_sided_join_in_an_overlay_is_logged_when_it_opens
    app = Host.new
    harness(app) do
      app.summon(HostOverlay.new(&side_by_side(panel("L", :right), panel("R", []))))

      assert_equal 1, warnings.size
      assert_match(/Panel "L" has join: :right, but the Panel to its right \("R"\) has no join: :left/, warnings.first)
    end
  end

  def test_a_repartition_that_makes_a_join_one_sided_in_an_overlay_is_logged
    app = Host.new
    harness(app) do
      overlay = HostOverlay.new(&side_by_side(panel("L", :right), panel("R", :left)))
      app.summon(overlay)
      overlay.layout = side_by_side(panel("L2", :right), panel("R2", []))
      overlay.repartition

      assert_equal 1, warnings.size
      assert_match(/Panel "L2" has join: :right/, warnings.first)
    end
  end

  def test_a_panel_in_the_app_below_is_not_a_neighbor_of_one_in_an_overlay
    app = Host.new(&side_by_side(text, panel("Below", [])))
    harness(app) do
      app.summon(HostOverlay.new(&side_by_side(panel("L", :right), nil)))

      assert_equal 1, warnings.size
      assert_match(/Panel "L" has join: :right, but no Panel is to its right/, warnings.first)
    end
  end

  # --- focus repair ---

  def test_with_no_survivor_focus_goes_to_the_first_focusable_sigil_now_in_the_overlay
    app = Host.new(&rows_of(Field.new(:a)))
    harness(app) do |h|
      z = Field.new(:z)
      overlay = HostOverlay.new(&rows_of(Field.new(:x), Field.new(:y)))
      app.summon(overlay)
      overlay.layout = rows_of(z)
      overlay.repartition

      assert_same z, h.focused
    end
  end

  def test_when_an_overlay_rebuilds_the_same_shape_focus_keeps_its_slot
    app = Host.new(&rows_of(Field.new(:a)))
    harness(app) do |h|
      overlay = HostOverlay.new(&rows_of(Field.new(:x), Field.new(:y)))
      app.summon(overlay)
      h.key(:tab)
      y2 = Field.new(:y2)
      overlay.layout = rows_of(Field.new(:x2), y2)
      overlay.repartition

      assert_same y2, h.focused
    end
  end

  def test_a_node_in_the_overlay_can_claim_focus_for_a_removed_sigil
    app = Host.new(&rows_of(Field.new(:a)))
    harness(app) do |h|
      x = Field.new(:x)
      y = Field.new(:y)
      claimer = Claimer.new(Field.new(:mine))
      overlay = HostOverlay.new(&rows_of(x, y, claimer))
      app.summon(overlay)
      overlay.layout = rows_of(y, claimer)
      overlay.repartition

      assert_same claimer.mine, h.focused
    end
  end

  def test_removing_the_focused_sigil_from_an_overlay_moves_focus_to_its_next_sigil_there
    a = Field.new(:a)
    app = Host.new(&rows_of(a))
    harness(app) do |h|
      x = Field.new(:x)
      y = Field.new(:y)
      overlay = HostOverlay.new(&rows_of(x, y))
      app.summon(overlay)
      overlay.layout = rows_of(y)
      overlay.repartition

      assert_same y, h.focused
      h.key(:escape)

      assert_same a, h.focused
    end
  end
end
