# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# decree reaches every open overlay and its nodes, after the App's
# tree, bottom overlay first, each overlay before its nodes.
class TestOverlayDecree < Minitest::Test
  class Listener
    include Thaum::Sigil

    attr_accessor :hook
    attr_reader :name

    def initialize(name, log)
      @name = name
      @log  = log
    end

    def inspect = "#<Listener #{@name}>"

    def on_decree(decree)
      @log << [@name, decree[:n]]
      hook&.call
    end

    def render(canvas:, theme:); end
  end

  class DecreeApp
    include Thaum::App

    def change_decree(hash) = decree(hash)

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

    def on_decree(decree) = @log << [@name, decree[:n]]
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 6, &)

  def listener(app, name) = Listener.new(name, app.log)
  def overlay(app, name, *items) = ListOverlay.new(name, app.log, *items)

  def test_a_decree_reaches_each_overlay_and_its_sigils_after_the_app_bottom_overlay_first
    app = DecreeApp.new
    harness(app) do
      app.summon(overlay(app, :o1, listener(app, :x)))
      app.summon(overlay(app, :o2, listener(app, :y)))
      app.log.clear
      app.change_decree(n: 1)

      assert_equal [[:a, 1], [:o1, 1], [:x, 1], [:o2, 1], [:y, 1]], app.log
    end
  end

  def test_a_sigil_repartitioned_out_of_an_overlay_during_the_decree_is_not_handed_it
    app = DecreeApp.new
    harness(app) do
      x = listener(app, :x)
      y = listener(app, :y)
      o = overlay(app, :o, x, y)
      app.summon(o)
      # Siblings' order is not promised, so whichever of x and y is handed
      # the decree first removes the other.
      [x, y].each do |sigil|
        sigil.hook = lambda do
          next unless o.items.size == 2

          o.items = [sigil]
          o.repartition
        end
      end
      app.log.clear
      app.change_decree(n: 1)
      kept = o.items.first.name

      assert_equal [[:a, 1], [:o, 1], [kept, 1]], app.log
    end
  end

  def test_an_overlay_dismissed_from_an_on_decree_still_gets_that_decree_and_ends_after
    app = DecreeApp.new
    harness(app) do
      o = overlay(app, :o, listener(app, :x))
      app.summon(o)
      app.a.hook = -> { o.dismiss }
      app.log.clear
      app.change_decree(n: 1)

      assert_equal [[:a, 1], [:o, 1], [:x, 1]], app.log
      assert_empty app.thaum_overlays
    end
  end

  def test_an_overlay_summoned_from_an_on_decree_opens_after_and_is_handed_it_once
    app = DecreeApp.new
    harness(app) do
      o = overlay(app, :o, listener(app, :x))
      app.a.hook = -> { app.summon(o) }
      app.log.clear
      app.change_decree(n: 1)

      assert_equal [[:a, 1], [:o, 1], [:x, 1]], app.log
      assert_equal [o], app.thaum_overlays
    end
  end
end
