# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Ending an overlay first dismisses every overlay summoned from it, newest
# first: those it summoned itself and those its Sigils summoned. Layers not
# summoned from it stay. An overlay whose opener leaves the tree is dismissed
# once the repartition that removed the opener has finished.
class TestOverlayCascade < Minitest::Test
  # A focusable Sigil that logs its callbacks as [hook, name].
  class Field
    include Thaum::Sigil

    attr_accessor :on_unmount_hook

    def initialize(name, log)
      @name = name
      @log  = log
    end

    def inspect = "#<Field #{@name}>"
    def on_focus = @log << [:focus, @name]
    def on_blur = @log << [:blur, @name]

    def on_unmount
      @log << [:unmount, @name]
      on_unmount_hook&.call
    end

    def render(canvas:, theme:); end
  end

  class CascadeApp
    include Thaum::App

    attr_reader :log, :a, :opener, :marker
    attr_accessor :show_opener, :swap, :show_marker

    def initialize
      @log = []
      @a = Field.new(:a, @log)
      @opener = Field.new(:opener, @log)
      @marker = Field.new(:marker, @log)
      @show_opener = true
      @swap = false
      @show_marker = false
    end

    def partition
      shown = @show_opener ? @opener : nil
      vertical do
        region(height: 1) { @swap ? shown : @a }
        region(height: 1) { @swap ? @a : shown }
        region(height: 1) { @show_marker ? @marker : nil }
        region(height: :fill) { nil }
      end
    end
  end

  # The given Sigils on rows 0, 1, ...; `shown` limits how many.
  class ListOverlay
    include Thaum::Overlay

    attr_reader :items
    attr_accessor :shown

    def initialize(*items)
      @items = items
      @shown = items.size
    end

    # Stands in for the user picking a value in the overlay: conclude is
    # private, so the overlay concludes itself through its own method.
    def answer(value) = conclude(value)

    def partition
      list = items.take(shown)
      vertical do
        list.each { |item| region(height: 1) { item } }
        region(height: :fill) { nil }
      end
    end
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 6, &)

  def field(app, name) = Field.new(name, app.log)

  def summon_logged(opener, overlay, log, name)
    opener.summon(overlay) do |on|
      on.conclude { |v| log << [:concluded, name, v] }
      on.dismiss  { log << [:dismissed, name] }
    end
  end

  def test_ending_an_overlay_dismisses_what_it_and_its_sigils_summoned_newest_first
    app = CascadeApp.new
    harness(app) do
      got = []
      x = field(app, :x)
      outer = summon_logged(app, ListOverlay.new(x), got, :outer)
      summon_logged(outer, ListOverlay.new(field(app, :y)), got, :by_overlay)
      summon_logged(x, ListOverlay.new(field(app, :z)), got, :by_sigil)
      outer.answer(1)

      assert_equal [%i[dismissed by_sigil], %i[dismissed by_overlay], [:concluded, :outer, 1]], got
      assert_empty app.thaum_overlays
    end
  end

  def test_the_cascade_reaches_overlays_summoned_by_overlays_it_dismisses
    app = CascadeApp.new
    harness(app) do
      got = []
      outer = summon_logged(app, ListOverlay.new(field(app, :x)), got, :outer)
      mid   = summon_logged(outer, ListOverlay.new(field(app, :y)), got, :mid)
      summon_logged(mid, ListOverlay.new(field(app, :z)), got, :leaf)
      outer.dismiss

      assert_equal [%i[dismissed leaf], %i[dismissed mid], %i[dismissed outer]], got
      assert_empty app.thaum_overlays
    end
  end

  def test_the_cascade_gives_the_keyboard_straight_back_to_the_layer_below
    app = CascadeApp.new
    harness(app) do |h|
      outer = app.summon(ListOverlay.new(field(app, :x)))
      outer.summon(ListOverlay.new(field(app, :y)))
      app.log.clear
      outer.dismiss

      assert_equal [%i[blur y], %i[unmount y], %i[unmount x], %i[focus a]], app.log
      assert_same app.a, h.focused
    end
  end

  def test_ending_an_overlay_below_the_top_leaves_layers_it_did_not_summon
    app = CascadeApp.new
    harness(app) do |h|
      got = []
      lower = summon_logged(app, ListOverlay.new(field(app, :x)), got, :lower)
      summon_logged(lower, ListOverlay.new(field(app, :y)), got, :child)
      w = field(app, :w)
      top = summon_logged(app, ListOverlay.new(w), got, :top)
      app.log.clear
      lower.answer(:done)

      assert_equal [%i[dismissed child], %i[concluded lower done]], got
      assert_equal [top], app.thaum_overlays
      assert_same w, h.focused
      assert_equal [%i[unmount y], %i[unmount x]], app.log
    end
  end

  def test_an_overlay_is_dismissed_when_its_opener_is_repartitioned_away
    app = CascadeApp.new
    harness(app) do |h|
      got = []
      summon_logged(app.opener, ListOverlay.new(field(app, :x)), got, :menu)
      summon_logged(app.opener, ListOverlay.new(field(app, :y)), got, :tooltip)
      app.show_opener = false
      app.repartition

      assert_equal [%i[dismissed tooltip], %i[dismissed menu]], got
      assert_empty app.thaum_overlays
      assert_same app.a, h.focused
    end
  end

  def test_an_overlay_stays_when_its_opener_moves_within_the_tree
    app = CascadeApp.new
    harness(app) do
      got = []
      summon_logged(app.opener, ListOverlay.new(field(app, :x)), got, :menu)
      app.swap = true
      app.repartition

      assert_empty got
      assert_equal 1, app.thaum_overlays.size
    end
  end

  def test_an_overlay_whose_opener_its_parent_overlay_repartitions_away_is_dismissed
    app = CascadeApp.new
    harness(app) do
      got = []
      opener = field(app, :o)
      parent = summon_logged(app, ListOverlay.new(field(app, :x), opener), got, :parent)
      summon_logged(opener, ListOverlay.new(field(app, :y)), got, :child)
      parent.shown = 1
      parent.repartition

      assert_equal [%i[dismissed child]], got
      assert_equal [parent], app.thaum_overlays
    end
  end

  def test_the_dismissal_waits_until_every_repartition_queued_meanwhile_has_run
    app = CascadeApp.new
    harness(app) do
      seen = []
      app.opener.on_unmount_hook = lambda do
        app.show_marker = true
        app.repartition
      end
      app.opener.summon(ListOverlay.new(field(app, :x))) do |on|
        on.dismiss { seen << app.marker.thaum_mounted }
      end
      app.show_opener = false
      app.repartition

      assert_equal [true], seen
    end
  end
end
