# frozen_string_literal: true

require "test_helper"

# Thaum::Runtime::Ticker on a real thread. Firings are read off a Queue with
# generous timeouts; timing assertions only bound from the safe side.
class TestTicker < Minitest::Test
  WAIT = 5

  def setup
    @tickers = []
  end

  def teardown
    @tickers.each(&:shutdown)
  end

  def test_fires_repeatedly
    fired = Thread::Queue.new
    build(0.01) { fired << now }.execute

    3.times { assert fired.pop(timeout: WAIT), "the ticker stopped firing" }
  end

  def test_does_not_fire_at_start
    fired = Thread::Queue.new
    started = now
    build(0.2) { fired << now }.execute

    first = fired.pop(timeout: WAIT)
    assert first, "the ticker never fired"
    assert_operator first - started, :>=, 0.19
  end

  # Fixed delay, not fixed rate: the next wait starts when the call returns,
  # so a call slower than the interval pushes the next one back by a whole
  # interval rather than firing again at once.
  def test_waits_a_full_interval_after_each_call
    returned = Thread::Queue.new
    called = Thread::Queue.new
    calls = 0
    build(0.1) do
      called << now
      calls += 1
      sleep 0.3 if calls == 1
      returned << now
    end.execute

    first_return = returned.pop(timeout: WAIT)
    assert called.pop(timeout: WAIT), "the ticker never fired"
    second_call = called.pop(timeout: WAIT)
    assert second_call, "the ticker didn't fire twice"
    assert_operator second_call - first_return, :>=, 0.09
  end

  def test_shutdown_is_prompt_mid_interval
    fired = Thread::Queue.new
    ticker = build(5) { fired << true }.execute
    sleep 0.05 # let the thread reach its wait

    started = now
    assert_equal true, ticker.shutdown
    assert_operator now - started, :<, 1
    assert_nil fired.pop(timeout: 0)
  end

  def test_no_call_after_shutdown
    fired = Thread::Queue.new
    ticker = build(0.01) { fired << true }.execute
    assert fired.pop(timeout: WAIT)

    ticker.shutdown
    fired.clear

    assert_nil fired.pop(timeout: 0.1)
  end

  def test_a_raising_call_does_not_stop_the_ticking
    fired = Thread::Queue.new
    calls = 0
    _, err = capture_io do
      build(0.01) do
        calls += 1
        raise "boom" if calls == 1

        fired << calls
      end.execute
      assert_equal 2, fired.pop(timeout: WAIT)
    end

    assert_empty err
  end

  def test_a_call_raising_a_non_standard_error_does_not_stop_the_ticking
    fired = Thread::Queue.new
    calls = 0
    ticker = build(0.01) do
      calls += 1
      raise NotImplementedError, "stub" if calls == 1

      fired << calls
    end.execute

    assert_equal 2, fired.pop(timeout: WAIT)
    assert_equal true, ticker.shutdown # a dead thread's join would re-raise here
  end

  def test_interval_must_be_a_positive_number
    [0, -1, nil, "1"].each do |bad|
      assert_raises(ArgumentError, bad.inspect) { Thaum::Runtime::Ticker.new(interval: bad) { nil } }
    end
  end

  def test_shutdown_before_execute_is_harmless
    assert_equal true, build(0.01) { nil }.shutdown
  end

  def test_execute_twice_starts_one_thread
    ticker = build(5) { nil }
    ticker.execute
    thread = ticker.instance_variable_get(:@thread)
    ticker.execute

    assert_same thread, ticker.instance_variable_get(:@thread)
  end

  private

  def build(interval, &)
    Thaum::Runtime::Ticker.new(interval:, &).tap { |ticker| @tickers << ticker }
  end

  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
end
