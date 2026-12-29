# frozen_string_literal: true

require "test_helper"
require "minitest/mock"
require "thaum/test"

# A Timer's first firing comes no sooner than its seconds after it was
# scheduled (for a node not yet mounted, after it mounted), and no later
# than the first tick after that. A tick's delta that began before the
# timer existed counts only from when it did.
#
# The first tests run the real Runtime::Loop and TickClock with a fake
# monotonic clock, as Thaum.run does, so a key can land between two ticks.
class TestTimerFirstFiring < Minitest::Test
  INTERVAL = 0.125 # exact in binary
  HALF     = 0.0625

  class Plain
    include Thaum::Sigil

    def render(canvas:, theme:) = canvas.text(content: "*", fg: theme.fg)
  end

  class KeyApp
    include Thaum::App

    attr_reader :fired, :plain, :extra
    attr_accessor :on_a

    def initialize(&schedule_at_start)
      @fired = []
      @plain = Plain.new
      @extra = Plain.new
      @shown = false
      schedule_at_start&.call(self)
    end

    def partition
      vertical do
        region(height: 1) { @plain }
        region(height: 1) { @extra } if @shown
      end
    end

    def on_key(_event) = on_a&.call

    def show_extra!
      @shown = true
      repartition
    end
  end

  def start(app)
    @now   = 100.0
    @queue = Thread::Queue.new
    @app   = app
    with_clock do
      @clock = Thaum::Runtime::TickClock.new(queue: @queue)
      @runtime = Thaum::Runtime::Loop.new(
        app:, queue: @queue, terminal: Thaum::Test::FakeTerminal.new(cols: 20, rows: 4),
        renderer: Thaum::Test::CapturingRenderer.new, cols: 20, rows: 4
      )
      @runtime.start
    end
  end

  def teardown = with_clock { @runtime&.shutdown }

  # The ISSUE's case: a key half a tick after a tick schedules a one-tick
  # timer; the next tick, half a tick after the key, must not fire it.
  def test_a_timer_scheduled_between_ticks_does_not_fire_on_the_next_tick
    start(KeyApp.new)
    @app.on_a = -> { @app.after(INTERVAL) { @app.fired << @now } }
    tick_after(INTERVAL)
    wait(HALF)
    key("a")

    tick_after(HALF)
    assert_empty @app.fired, "fired #{HALF}s after it was scheduled for #{INTERVAL}s"

    tick_after(INTERVAL)
    assert_equal [100.0 + (3 * INTERVAL)], @app.fired, "not at the first tick once due"
  end

  def test_a_sigils_timer_scheduled_between_ticks_does_not_fire_on_the_next_tick
    start(KeyApp.new)
    @app.on_a = -> { @app.plain.after(INTERVAL) { @app.fired << @now } }
    tick_after(INTERVAL)
    wait(HALF)
    key("a")

    tick_after(HALF)
    assert_empty @app.fired, "fired #{HALF}s after it was scheduled for #{INTERVAL}s"

    tick_after(INTERVAL)
    assert_equal [100.0 + (3 * INTERVAL)], @app.fired
  end

  def test_scheduling_through_the_nodes_scheduler_counts_from_then_too
    start(KeyApp.new)
    @app.on_a = -> { @app.plain.scheduler.after(INTERVAL) { @app.fired << @now } }
    tick_after(INTERVAL)
    wait(HALF)
    key("a")

    tick_after(HALF)
    assert_empty @app.fired

    tick_after(INTERVAL)
    assert_equal [100.0 + (3 * INTERVAL)], @app.fired
  end

  # No later than the first tick once due: a timer shorter than what is
  # left of the tick's delta fires at that tick.
  def test_a_timer_due_before_the_next_tick_fires_at_it
    start(KeyApp.new)
    @app.on_a = -> { @app.after(HALF / 2) { @app.fired << @now } }
    tick_after(INTERVAL)
    wait(HALF)
    key("a")

    tick_after(HALF)
    assert_equal [100.0 + (2 * INTERVAL)], @app.fired
  end

  # Later firings keep the phase: the first came half a tick late, so the
  # second follows it by one tick, as `every` always has.
  def test_a_repeating_timer_scheduled_between_ticks_carries_its_first_overshoot
    start(KeyApp.new)
    @app.on_a = -> { @app.every(INTERVAL) { @app.fired << @now } }
    tick_after(INTERVAL)
    wait(HALF)
    key("a")
    tick_after(HALF)
    tick_after(INTERVAL)
    tick_after(INTERVAL)

    assert_equal [100.0 + (3 * INTERVAL), 100.0 + (4 * INTERVAL)], @app.fired
  end

  # Scheduled long before its node mounts; it counts from the mount, which
  # lands between two ticks.
  def test_a_timer_on_a_node_not_yet_mounted_counts_from_the_mount
    start(KeyApp.new)
    extra = @app.extra
    extra.after(INTERVAL) { @app.fired << @now }
    tick_after(INTERVAL)
    tick_after(INTERVAL)
    wait(HALF)
    @app.on_a = -> { @app.show_extra! }
    key("a")

    tick_after(HALF)
    assert_empty @app.fired, "fired #{HALF}s after its node mounted"

    tick_after(INTERVAL)
    assert_equal 1, @app.fired.size
  end

  # The App's timers scheduled in initialize count from when its loop
  # starts, not from when the tick clock was built.
  def test_the_apps_timer_scheduled_before_the_loop_starts_counts_from_the_start
    app = KeyApp.new { |a| a.after(INTERVAL) { a.fired << @now } }
    @now   = 100.0
    @queue = Thread::Queue.new
    @app   = app
    with_clock { @clock = Thaum::Runtime::TickClock.new(queue: @queue) }
    wait(HALF)
    with_clock do
      @runtime = Thaum::Runtime::Loop.new(
        app:, queue: @queue, terminal: Thaum::Test::FakeTerminal.new(cols: 20, rows: 4),
        renderer: Thaum::Test::CapturingRenderer.new, cols: 20, rows: 4
      )
      @runtime.start
    end

    tick_after(HALF)
    assert_empty @app.fired

    tick_after(INTERVAL)
    assert_equal 1, @app.fired.size
  end

  # --- under the Harness, where time moves only on a tick ---

  class Child < Plain
    attr_reader :fired

    def initialize
      super
      @fired = []
    end
  end

  class TickingApp
    include Thaum::App

    attr_reader :child

    def initialize
      @child = Child.new
      @ticks = 0
    end

    def partition = vertical { region(height: 1) { @child } }

    # The App ticks before its tree, so the child's timers advance later
    # in this same tick.
    def on_tick(event)
      @ticks += 1
      @child.after(0.1) { @child.fired << event.time.round(6) } if @ticks == 1
    end
  end

  def test_a_timer_scheduled_on_a_later_node_during_a_tick_waits_for_the_next
    Thaum::Test::Harness.run(TickingApp.new) do |h|
      h.tick(delta: 0.1)
      assert_empty h.app.child.fired, "fired in the tick that scheduled it"

      h.tick(delta: 0.1)
      assert_equal [0.1], h.app.child.fired
    end
  end

  def test_under_the_harness_a_key_between_ticks_is_at_the_last_ticks_time
    Thaum::Test::Harness.run(TickingApp.new) do |h|
      h.tick(delta: 0.1)
      h.tick(delta: 0.1)
      fired = []
      h.app.child.after(0.3) { fired << true }
      h.tick(delta: 0.2)
      assert_empty fired

      h.tick(delta: 0.1)
      assert_equal [true], fired
    end
  end

  private

  def with_clock(&) = Process.stub(:clock_gettime, ->(*) { @now }, &)
  def wait(seconds) = (@now += seconds)

  def tick_after(seconds)
    wait(seconds)
    @clock.request
    with_clock { @runtime.drain }
  end

  def key(name)
    @queue.push(Thaum::KeyEvent.new(key: name))
    with_clock { @runtime.drain }
  end
end
