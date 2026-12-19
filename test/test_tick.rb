# frozen_string_literal: true

require "test_helper"

class TestTick < Minitest::Test
  class TickingSigil
    include Thaum::Sigil

    attr_reader :ticks

    def initialize = (@ticks = [])
    def on_tick(event) = (@ticks << event)
  end

  class TickingApp
    include Thaum::App

    attr_reader :ticks, :order, :left, :right

    def initialize
      @left   = TickingSigil.new
      @right  = TickingSigil.new
      @ticks  = []
      @order  = []
    end

    def partition
      horizontal do
        region(width: :fill) { @left }
        region(width: :fill) { @right }
      end
    end

    def on_tick(event)
      @ticks << event
      @order << :app
    end
  end

  def setup
    @app = TickingApp.new
    @app.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24))
    @app.thaum_wire_sigils
  end

  def test_tick_event_has_time_and_delta
    evt = Thaum::TickEvent.new(time: 1.5, delta: 0.1)
    assert_in_delta 1.5, evt.time
    assert_in_delta 0.1, evt.delta
  end

  def test_dispatch_routes_tick_to_app_first_then_leaves
    @app.left.define_singleton_method(:on_tick) do |e|
      @ticks << e
      @thaum_app.order << :left
    end
    @app.right.define_singleton_method(:on_tick) do |e|
      @ticks << e
      @thaum_app.order << :right
    end

    evt = Thaum::TickEvent.new(time: 1.0, delta: 0.1)
    Thaum::Runtime::Dispatch.from_queue(app: @app, event: evt)

    assert_equal %i[app left right], @app.order
    assert_equal [evt], @app.ticks
    assert_equal [evt], @app.left.ticks
    assert_equal [evt], @app.right.ticks
  end

  def test_tick_does_not_set_dirty_by_default
    refute @app.thaum_dirty?
    Thaum::Runtime::Dispatch.from_queue(app: @app, event: Thaum::TickEvent.new(time: 1.0, delta: 0.1))
    refute @app.thaum_dirty?, "tick alone should not request render"
  end

  def test_tick_handler_can_request_render
    @app.define_singleton_method(:on_tick) { |_e| request_render }
    Thaum::Runtime::Dispatch.from_queue(app: @app, event: Thaum::TickEvent.new(time: 1.0, delta: 0.1))
    assert @app.thaum_dirty?
  end

  # --- scheduler advancement ---

  def dispatch_tick(delta)
    Thaum::Runtime::Dispatch.from_queue(app: @app, event: Thaum::TickEvent.new(time: 0.0, delta:))
  end

  def test_tick_advances_app_timers
    fired = false
    @app.after(0.2) { fired = true }

    dispatch_tick(0.1)

    refute fired

    dispatch_tick(0.1)

    assert fired
  end

  def test_tick_advances_sigil_timers
    fired = false
    @app.left.after(0.1) { fired = true }
    dispatch_tick(0.1)

    assert fired
  end

  def test_timers_advance_even_when_on_tick_is_overridden_without_super
    fired = false
    @app.left.after(0.1) { fired = true }
    @app.left.define_singleton_method(:on_tick) { |_e| nil }
    dispatch_tick(0.1)

    assert fired, "framework advances the scheduler independently of on_tick"
  end

  def test_recurring_timer_fires_once_per_dispatched_tick
    fires = 0
    @app.left.every(0.1) { fires += 1 }
    3.times { dispatch_tick(0.1) }

    assert_equal 3, fires
  end

  def test_timers_stop_when_the_sigil_leaves_the_tree
    fires = 0
    orphan = @app.left
    orphan.every(0.1) { fires += 1 }
    dispatch_tick(0.1)

    assert_equal 1, fires

    # Repartition to a tree that no longer contains `orphan`.
    replacement = TickingSigil.new
    @app.define_singleton_method(:partition) do
      horizontal { region(width: :fill) { replacement } }
    end
    @app.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24))
    @app.thaum_wire_sigils
    dispatch_tick(0.1)

    assert_equal 1, fires, "a sigil removed from the tree stops being ticked"
  end

  def test_modal_sigil_timers_advance
    fired = false
    modal = TickingSigil.new
    @app.show_modal(sigil: modal, width: 10, height: 3)
    modal.after(0.1) { fired = true }
    dispatch_tick(0.1)

    assert fired
  end
end
