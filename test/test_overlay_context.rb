# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# update_context reaches every open overlay and its nodes, after the App's
# tree, bottom overlay first, each overlay before its nodes.
class TestOverlayContext < Minitest::Test
  class Listener
    include Thaum::Sigil

    attr_accessor :hook

    def initialize(name, log)
      @name = name
      @log  = log
    end

    def inspect = "#<Listener #{@name}>"

    def on_update(context)
      @log << [@name, context[:n]]
      hook&.call
    end

    def render(canvas:, theme:); end
  end

  class ContextApp
    include Thaum::App

    def change_context(hash) = update_context(hash)

    attr_reader :log, :a

    def initialize
      @log = []
      @a = Listener.new(:a, @log)
    end

    def partition
      vertical do
        region(height: 1) { @a }
        region(height: :fill) { nil }
      end
    end
  end

  class ListOverlay
    include Thaum::Overlay

    attr_accessor :items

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

    def on_update(context) = @log << [@name, context[:n]]
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 6, &)

  def listener(app, name) = Listener.new(name, app.log)
  def overlay(app, name, *items) = ListOverlay.new(name, app.log, *items)

  def test_an_update_reaches_each_overlay_and_its_sigils_after_the_app_bottom_overlay_first
    app = ContextApp.new
    harness(app) do
      app.summon(overlay(app, :o1, listener(app, :x)))
      app.summon(overlay(app, :o2, listener(app, :y)))
      app.log.clear
      app.change_context(n: 1)

      assert_equal [[:a, 1], [:o1, 1], [:x, 1], [:o2, 1], [:y, 1]], app.log
    end
  end

  def test_a_sigil_repartitioned_out_of_an_overlay_during_the_update_is_not_handed_it
    app = ContextApp.new
    harness(app) do
      x = listener(app, :x)
      y = listener(app, :y)
      o = overlay(app, :o, x, y)
      app.summon(o)
      x.hook = lambda do
        o.items = [x]
        o.repartition
      end
      app.log.clear
      app.change_context(n: 1)

      assert_equal [[:a, 1], [:o, 1], [:x, 1]], app.log
    end
  end

  def test_an_overlay_dismissed_from_an_on_update_still_gets_that_update_and_ends_after
    app = ContextApp.new
    harness(app) do
      o = overlay(app, :o, listener(app, :x))
      app.summon(o)
      app.a.hook = -> { o.dismiss }
      app.log.clear
      app.change_context(n: 1)

      assert_equal [[:a, 1], [:o, 1], [:x, 1]], app.log
      assert_empty app.thaum_overlays
    end
  end

  def test_an_overlay_summoned_from_an_on_update_opens_after_and_is_handed_it_once
    app = ContextApp.new
    harness(app) do
      o = overlay(app, :o, listener(app, :x))
      app.a.hook = -> { app.summon(o) }
      app.log.clear
      app.change_context(n: 1)

      assert_equal [[:a, 1], [:o, 1], [:x, 1]], app.log
      assert_equal [o], app.thaum_overlays
    end
  end
end
