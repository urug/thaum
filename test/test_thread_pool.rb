# frozen_string_literal: true

require "test_helper"
require "timeout"
require "minitest/mock"

# Thaum::Runtime::ThreadPool on real threads. Every wait is on a Queue with a
# generous timeout, so a slow machine only makes these slower, not flaky.
class TestThreadPool < Minitest::Test
  WAIT = 5

  def setup
    @pools = []
  end

  def teardown
    @pools.each(&:kill)
  end

  def test_jobs_run_concurrently
    pool = build(3)
    arrived = Thread::Queue.new
    release = Thread::Queue.new
    3.times do
      pool.post do
        arrived << true
        release.pop
      end
    end

    # Three jobs each blocked on release are all running at once.
    3.times { assert pop(arrived), "a job didn't start while the others were blocked" }
  ensure
    release&.close
  end

  def test_shutdown_lets_queued_jobs_finish
    pool = build(1)
    gate = Thread::Queue.new
    done = Thread::Queue.new
    pool.post { gate.pop }
    3.times { |i| pool.post { done << i } }

    pool.shutdown
    gate << :go

    assert pool.wait_for_termination(WAIT)
    assert_equal [0, 1, 2], Array.new(3) { done.pop(timeout: 0) }
  end

  def test_post_after_shutdown_raises_thaum_error
    pool = build(1)
    pool.shutdown

    error = assert_raises(Thaum::Error) { pool.post { nil } }
    assert_match(/shut down/, error.message)
  end

  def test_post_returns_true
    assert_equal(true, build(1).post { nil })
  end

  def test_post_without_a_block_raises
    assert_raises(ArgumentError) { build(1).post }
  end

  def test_a_raising_job_does_not_kill_its_worker
    pool = build(1)
    done = Thread::Queue.new
    pool.post { raise "boom" }
    pool.post { done << :ran }

    assert_equal :ran, pop(done)
  end

  def test_a_job_raising_a_non_standard_error_does_not_kill_its_worker
    pool = build(1)
    done = Thread::Queue.new
    pool.post { raise NotImplementedError, "stub" }
    pool.post { done << :ran }

    assert_equal :ran, pop(done)
    pool.shutdown
    assert pool.wait_for_termination(WAIT) # a dead worker's join would re-raise here
  end

  def test_a_raising_job_is_not_reported
    pool = build(1)
    done = Thread::Queue.new
    out, err = capture_io do
      pool.post { raise "boom" }
      pool.post { done << :ran }
      pop(done)
    end

    assert_empty out
    assert_empty err
  end

  def test_wait_for_termination_is_false_on_timeout
    pool = build(1)
    gate = Thread::Queue.new
    pool.post { gate.pop }
    pool.shutdown

    refute pool.wait_for_termination(0.05)
  ensure
    gate&.close
  end

  def test_wait_for_termination_is_true_once_drained
    pool = build(2)
    pool.post { nil }
    pool.shutdown

    assert_equal true, pool.wait_for_termination(WAIT)
  end

  def test_kill_stops_workers_mid_job
    pool = build(1)
    started = Thread::Queue.new
    pool.post do
      started << true
      sleep
    end
    pop(started)

    pool.kill

    assert pool.wait_for_termination(WAIT)
  end

  def test_kill_drops_queued_jobs_and_refuses_new_ones
    pool = build(1)
    started = Thread::Queue.new
    ran = Thread::Queue.new
    pool.post do
      started << true
      sleep
    end
    pool.post { ran << :queued }
    pop(started)

    pool.kill
    pool.wait_for_termination(WAIT)

    assert_nil ran.pop(timeout: 0)
    assert_raises(Thaum::Error) { pool.post { nil } }
  end

  def test_workers_started_before_a_failed_thread_start_are_stopped
    started = []
    calls = 0
    real_new = Thread.method(:new)
    failing_new = lambda do |*args, &block|
      calls += 1
      raise ThreadError, "can't create Thread" if calls == 3

      real_new.call(*args, &block).tap { |thread| started << thread }
    end

    Thread.stub(:new, failing_new) do
      assert_raises(ThreadError) { Thaum::Runtime::ThreadPool.new(4) }
    end

    assert_equal 2, started.size
    assert(started.all? { |thread| thread.join(WAIT) }, "a worker started before the failure is still running")
  end

  def test_size_must_be_a_positive_integer
    assert_raises(ArgumentError) { Thaum::Runtime::ThreadPool.new(0) }
    assert_raises(ArgumentError) { Thaum::Runtime::ThreadPool.new(nil) }
  end

  # The realistic path to a post after shutdown: a background Action starts
  # another while Thaum.run tears down. The second is refused with a
  # Thaum::Error, which the first Action's own guard reports.
  class Chained
    include Thaum::Action

    def first(gate)
      gate.pop
      Chained.second
    end

    def second = nil
  end

  def test_an_action_started_after_shutdown_is_reported_not_leaked
    pool = build(1)
    prev_pool = Thaum::Action.pool
    Thaum::Action.pool = pool
    gate = Thread::Queue.new
    _, err = capture_io do
      Chained.first(gate)
      pool.shutdown
      gate << :go
      assert pool.wait_for_termination(WAIT)
    end

    assert_match(/unhandled exception in TestThreadPool::Chained#first: Thaum::Error: .*shut down/, err)
    refute_match(/ClosedQueueError/, err)
  ensure
    Thaum::Action.pool = prev_pool
  end

  private

  def build(size)
    Thaum::Runtime::ThreadPool.new(size).tap { |pool| @pools << pool }
  end

  def pop(queue) = queue.pop(timeout: WAIT)
end
