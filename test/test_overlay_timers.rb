# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Each tick advances every overlay's own timers and its nodes' timers, and
# runs their on_tick, after the App's tree, bottom overlay first. Order
# among siblings is not promised, so these tests compare it as a set.
class TestOverlayTimers < Minitest::Test
  class Ticker
    include Thaum::Sigil

    attr_accessor :hook

    def initialize(name, log)
      @name = name
      @log  = log
    end

    def inspect = "#<Ticker #{@name}>"

    def on_tick(_event)
      @log << [:tick, @name]
      hook&.call
    end

    def render(canvas:, theme:); end
  end

  class TickApp
    include Thaum::App

    attr_reader :log, :a, :b
    attr_accessor :hook

    def initialize
      @log = []
      @a = Ticker.new(:a, @log)
      @b = Ticker.new(:b, @log)
    end

    def partition
      vertical do
        region(height: 1) { @a }
        region(height: 1) { @b }
        region(height: :fill) { nil }
      end
    end

    def on_tick(_event)
      @log << %i[tick app]
      hook&.call
    end
  end

  class ListOverlay
    include Thaum::Overlay

    attr_accessor :items, :hook

    def initialize(name, log, *items)
      @name  = name
      @log   = log
      @items = items
    end

    def inspect = "#<ListOverlay #{@name}>"

    def partition
      list = items
      vertical do
        list.each { |item| region(height: 1) { item } }
        region(height: :fill) { nil }
      end
    end

    def on_tick(_event)
      @log << [:tick, @name]
      hook&.call
    end
  end

  # Ticks before the node inside it, so its hook can change the tree after
  # this Octagram's turn and before its child's.
  class Wrapper
    include Thaum::Octagram

    attr_accessor :hook

    def initialize(name, log, child)
      @name  = name
      @log   = log
      @child = child
    end

    def inspect = "#<Wrapper #{@name}>"

    def partition
      child = @child
      vertical { region(height: :fill) { child } }
    end

    def on_tick(_event)
      @log << [:tick, @name]
      hook&.call
    end

    def render(canvas:, theme:); end
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 6, &)

  def ticker(app, name) = Ticker.new(name, app.log)
  def overlay(app, name, *items) = ListOverlay.new(name, app.log, *items)
  def wrapper(app, name, child) = Wrapper.new(name, app.log, child)

  # Cuts the log into consecutive segments of the expected sizes: the
  # segments tick in order, the names within one (siblings) in any order,
  # and nothing ticks after the last.
  def assert_ticked_in_segments(segments, log)
    rest = log.map { |(_, name)| name }
    actual = segments.map { |segment| rest.shift(segment.size).sort }

    assert_equal segments.map(&:sort) + [[]], actual + [rest], "ticked #{log.map(&:last).inspect}"
  end

  def test_an_overlay_and_its_sigils_tick_after_the_app_bottom_overlay_first
    app = TickApp.new
    harness(app) do |h|
      app.summon(overlay(app, :o1, ticker(app, :x)))
      app.summon(overlay(app, :o2, ticker(app, :y)))
      app.log.clear
      h.tick

      assert_ticked_in_segments [%i[app], %i[a b], %i[o1], %i[x], %i[o2], %i[y]], app.log
    end
  end

  def test_an_overlays_own_timers_and_its_sigils_timers_advance
    app = TickApp.new
    harness(app) do |h|
      x = ticker(app, :x)
      o = overlay(app, :o, x)
      fired = []
      app.summon(o)
      o.after(0.15) { fired << :o }
      x.every(0.1) { fired << :x }
      h.tick
      h.tick

      assert_equal %i[x o x], fired
    end
  end

  def test_ending_an_overlay_cancels_its_timers_so_summoning_it_again_starts_clean
    app = TickApp.new
    harness(app) do |h|
      x = ticker(app, :x)
      o = overlay(app, :o, x)
      fired = []
      app.summon(o)
      o.after(0.1) { fired << :o }
      x.after(0.1) { fired << :x }
      o.dismiss
      app.summon(o)
      h.tick

      assert_empty fired
    end
  end

  # w ticks before y inside it, so dismissing from w stops the walk between.
  def test_an_overlay_dismissed_during_the_tick_is_not_ticked_further
    app = TickApp.new
    harness(app) do |h|
      w = wrapper(app, :w, ticker(app, :y))
      o = overlay(app, :o, w)
      app.summon(o)
      w.hook = -> { o.dismiss }
      app.log.clear
      h.tick

      assert_ticked_in_segments [%i[app], %i[a b], %i[o], %i[w]], app.log
    end
  end

  def test_an_overlay_dismissed_before_its_turn_is_not_ticked
    app = TickApp.new
    harness(app) do |h|
      o = overlay(app, :o, ticker(app, :x))
      app.summon(o)
      app.hook = -> { o.dismiss }
      app.log.clear
      h.tick

      assert_ticked_in_segments [%i[app], %i[a b]], app.log
    end
  end

  # The walk is over a copy of the stack, so o1 leaving it does not shift
  # o2 out of its turn.
  def test_an_overlay_that_ends_itself_in_its_tick_leaves_the_one_above_its_turn
    app = TickApp.new
    harness(app) do |h|
      o1 = overlay(app, :o1, ticker(app, :x))
      app.summon(o1)
      app.summon(overlay(app, :o2, ticker(app, :y)))
      o1.hook = -> { o1.dismiss }
      app.log.clear
      h.tick

      assert_ticked_in_segments [%i[app], %i[a b], %i[o1], %i[o2], %i[y]], app.log
    end
  end

  def test_an_overlay_summoned_during_the_tick_waits_for_the_next
    app = TickApp.new
    harness(app) do |h|
      o = overlay(app, :o, ticker(app, :x))
      app.hook = -> { app.summon(o) unless app.thaum_overlays.include?(o) }
      app.log.clear
      h.tick

      assert_ticked_in_segments [%i[app], %i[a b]], app.log
      app.log.clear
      h.tick

      assert_ticked_in_segments [%i[app], %i[a b], %i[o], %i[x]], app.log
    end
  end

  # w ticks before y inside it, so repartitioning w (and y with it) out of
  # the overlay from w happens after the walk's snapshot holds y.
  def test_a_sigil_repartitioned_out_of_an_overlay_during_the_tick_is_not_ticked
    app = TickApp.new
    harness(app) do |h|
      w = wrapper(app, :w, ticker(app, :y))
      o = overlay(app, :o, w)
      app.summon(o)
      w.hook = lambda do
        o.items = []
        o.repartition
      end
      app.log.clear
      h.tick

      assert_ticked_in_segments [%i[app], %i[a b], %i[o], %i[w]], app.log
    end
  end
end
