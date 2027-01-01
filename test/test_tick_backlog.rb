# frozen_string_literal: true

require "test_helper"
require "minitest/mock"
require "thaum/test"

# The tick timer keeps firing while the main thread is stuck in a handler.
# These run the real build_tick_task body and the real Runtime::Loop on one thread
# with a fake clock: `beat` is one firing of the timer, `elapse` moves time
# and fires the beats that fall inside it. No sleeps, no background threads.
class TestTickBacklog < Minitest::Test
  INTERVAL = 0.125 # exact in binary, so timers come due on the beat

  class RecordingApp
    include Thaum::App

    attr_reader :log, :deltas
    attr_accessor :during_tick, :during_key

    def initialize
      @log    = []
      @deltas = []
    end

    def on_tick(event)
      @log << :tick
      @deltas << event.delta
      run_once(:during_tick)
    end

    def on_key(event)
      @log << event.key
      run_once(:during_key)
    end

    private

    def run_once(name)
      hook = public_send(name)
      public_send(:"#{name}=", nil)
      hook&.call
    end
  end

  def setup
    @now   = 100.0
    @queue = Thread::Queue.new
    @app   = RecordingApp.new
    @beat  = capture_timer_body
    @runtime = Thaum::Runtime::Loop.new(
      app: @app, queue: @queue, terminal: Thaum::Test::FakeTerminal.new(cols: 80, rows: 24),
      renderer: Thaum::Test::CapturingRenderer.new, cols: 80, rows: 24
    )
    @runtime.start
  end

  def test_only_one_tick_is_queued_while_a_handler_blocks
    @app.during_key = -> { elapse(2.0) }
    with_clock { @runtime.process(key("a")) }

    assert_equal 1, @queue.size
  end

  def test_a_recurring_timer_fires_once_after_a_blocking_callback
    fired = 0
    with_clock do
      @app.every(INTERVAL) do
        fired += 1
        elapse(2.0) if fired == 1
      end
    end

    elapse(INTERVAL)
    drain
    assert_equal 1, fired

    elapse(INTERVAL)
    drain
    assert_equal 2, fired, "the 2s stall is one late tick, not sixteen"
  end

  def test_delta_runs_up_to_when_the_tick_is_processed
    elapse(INTERVAL) # queued here...
    elapse(0.5)      # ...but the main thread only gets to it here
    drain
    elapse(INTERVAL)
    drain

    assert_equal 2, @app.deltas.size
    assert_in_delta 0.625, @app.deltas[0]
    assert_in_delta 0.125, @app.deltas[1]
  end

  def test_input_during_a_slow_on_tick_is_handled_before_the_next_tick
    @app.during_tick = lambda do
      elapse(0.25)
      @queue.push(key("a"))
      elapse(0.125)
    end
    elapse(INTERVAL)
    drain
    assert_equal [:tick, "a"], @app.log

    elapse(INTERVAL)
    drain
    assert_equal [:tick, "a", :tick], @app.log
    assert_in_delta 0.5, @app.deltas.last, 0.001, "the slow on_tick's own time is in the next delta"
  end

  def test_a_tick_queued_across_a_suspend_is_delivered_and_ticking_continues
    elapse(INTERVAL)
    suspend_for(60.0)
    drain
    assert_equal 1, @app.deltas.size
    assert_in_delta 60.125, @app.deltas[0]

    elapse(INTERVAL)
    drain
    assert_equal 2, @app.deltas.size, "ticks must not stop after a resume"
    assert_in_delta 0.125, @app.deltas[1]
  end

  # The wait for :resume never runs here, so the tick is still in the queue.
  def test_a_failed_stop_leaves_the_queued_tick_as_the_only_one
    elapse(INTERVAL)
    capture_io { suspend_for(0) { raise Errno::EPERM } }
    elapse(INTERVAL)
    assert_equal 1, @queue.size

    drain
    assert_equal 1, @app.deltas.size
    assert_in_delta 0.25, @app.deltas[0]
  end

  private

  def key(name) = Thaum::KeyEvent.new(key: name)

  # Re-entrant, because a handler run by `drain` can call `elapse`.
  def with_clock(&)
    return yield if @clock_stubbed

    @clock_stubbed = true
    begin
      Process.stub(:clock_gettime, ->(*) { @now }, &)
    ensure
      @clock_stubbed = false
    end
  end

  def drain = with_clock { @runtime.drain }

  # Timer firings land on the interval; time left over just passes.
  def elapse(seconds)
    target = @now + seconds
    with_clock do
      (seconds / INTERVAL).round.times do
        @now += INTERVAL
        @beat.call
      end
    end
    @now = target
  end

  def suspend_for(seconds)
    stopped = lambda do |*|
      yield if block_given?
      @now += seconds # the timer thread is stopped too: no beats
      @queue.push(:resume)
    end
    Process.stub(:kill, stopped) { with_clock { @runtime.process(:suspend) } }
  end

  def capture_timer_body
    body = nil
    capture = lambda do |**, &block|
      body = block
      nil
    end
    Thaum::Runtime::Ticker.stub(:new, capture) do
      with_clock { Thaum::Runtime::Session.build_tick_task(queue: @queue, interval: INTERVAL) }
    end
    body
  end
end
