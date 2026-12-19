# frozen_string_literal: true

require "test_helper"

class TestScheduler < Minitest::Test
  def setup
    @scheduler = Thaum::Scheduler.new
    @fired = 0
  end

  def counting = -> { @fired += 1 }

  # --- after: one-shot ---

  def test_after_does_not_fire_before_the_interval
    @scheduler.after(0.5, &counting)
    @scheduler.advance(0.4)

    assert_equal 0, @fired
  end

  def test_after_fires_at_the_exact_boundary
    @scheduler.after(0.5, &counting)
    @scheduler.advance(0.5)

    assert_equal 1, @fired
  end

  def test_after_fires_once_past_the_boundary
    @scheduler.after(0.5, &counting)
    @scheduler.advance(0.9)

    assert_equal 1, @fired
  end

  def test_after_accumulates_sub_interval_advances
    @scheduler.after(0.5, &counting)
    @scheduler.advance(0.3)

    assert_equal 0, @fired

    @scheduler.advance(0.3)

    assert_equal 1, @fired
  end

  def test_after_never_fires_twice
    @scheduler.after(0.5, &counting)
    4.times { @scheduler.advance(0.5) }

    assert_equal 1, @fired
  end

  def test_after_retires_once_fired
    @scheduler.after(0.5, &counting)
    @scheduler.advance(0.5)

    assert_equal 0, @scheduler.count
  end

  # --- every: recurring ---

  def test_every_fires_on_each_interval
    @scheduler.every(0.5, &counting)
    3.times { @scheduler.advance(0.5) }

    assert_equal 3, @fired
  end

  def test_every_stays_registered
    @scheduler.every(0.5, &counting)
    @scheduler.advance(0.5)

    assert_equal 1, @scheduler.count
  end

  def test_every_fires_once_per_advance_regardless_of_delta
    @scheduler.every(1.0, &counting)
    @scheduler.advance(30.0)

    assert_equal 1, @fired, "a 30s stall must not fire an every(1.0) thirty times"
  end

  def test_every_drops_the_backlog_after_a_large_delta
    @scheduler.every(1.0, &counting)
    @scheduler.advance(30.0)
    @scheduler.advance(0.5)

    assert_equal 1, @fired, "backlog is dropped, so a half-interval advance must not fire"

    @scheduler.advance(0.5)

    assert_equal 2, @fired
  end

  def test_every_preserves_phase_across_ragged_advances
    @scheduler.every(1.0, &counting)
    # 0.6 + 0.6 = 1.2 → fires, 0.2 of overshoot carried forward.
    @scheduler.advance(0.6)
    @scheduler.advance(0.6)

    assert_equal 1, @fired

    # Only 0.8 remains until the next firing, not a full 1.0.
    @scheduler.advance(0.8)

    assert_equal 2, @fired
  end

  # --- cancellation ---

  def test_cancel_prevents_firing
    timer = @scheduler.after(0.5, &counting)
    timer.cancel
    @scheduler.advance(1.0)

    assert_equal 0, @fired
  end

  def test_cancelled_predicate
    timer = @scheduler.after(0.5, &counting)

    refute_predicate timer, :cancelled?

    timer.cancel

    assert_predicate timer, :cancelled?
  end

  def test_cancelled_timer_is_dropped_from_the_scheduler
    timer = @scheduler.every(0.5, &counting)
    timer.cancel
    @scheduler.advance(0.5)

    assert_equal 0, @scheduler.count
  end

  def test_recurring_timer_can_cancel_itself_from_its_own_callback
    timer = nil
    timer = @scheduler.every(0.5) do
      @fired += 1
      timer.cancel
    end
    3.times { @scheduler.advance(0.5) }

    assert_equal 1, @fired
    assert_equal 0, @scheduler.count
  end

  def test_callback_can_cancel_another_timer_before_it_advances
    victim = nil
    @scheduler.every(0.5) { victim.cancel }
    victim = @scheduler.every(0.5, &counting)
    @scheduler.advance(0.5)

    assert_equal 0, @fired
  end

  # --- cancel_all (unmount) ---

  def test_cancel_all_cancels_and_drops_every_timer
    timers = [@scheduler.every(0.5, &counting), @scheduler.after(0.5, &counting)]
    @scheduler.cancel_all
    @scheduler.advance(0.5)

    assert_equal 0, @fired
    assert_equal 0, @scheduler.count
    assert timers.all?(&:cancelled?)
  end

  def test_cancel_all_from_a_callback_keeps_timers_scheduled_after_it
    @scheduler.every(0.5) do
      @scheduler.cancel_all # unmount…
      @scheduler.every(0.5, &counting) # …and remount in the same callback
    end
    @scheduler.every(0.5, &counting) # cancelled before it advances
    @scheduler.advance(0.5)

    assert_equal 0, @fired
    assert_equal 1, @scheduler.count

    @scheduler.advance(0.5)

    assert_equal 1, @fired
  end

  # --- scheduling from inside a callback ---

  def test_timer_scheduled_from_a_callback_does_not_fire_in_the_same_advance
    @scheduler.every(0.5) { @scheduler.after(0.1, &counting) }
    @scheduler.advance(0.5)

    assert_equal 0, @fired, "the new timer must wait for the next advance"

    @scheduler.advance(0.1)

    assert_equal 1, @fired
  end

  # --- failure isolation ---

  def test_raising_callback_is_swallowed
    @scheduler.after(0.5) { raise "kaboom" }
    err = capture_io { @scheduler.advance(0.5) }.last

    assert_match(/kaboom/, err)
  end

  def test_recurring_timer_survives_a_raising_callback
    calls = 0
    @scheduler.every(0.5) do
      calls += 1
      raise "kaboom"
    end
    capture_io { 3.times { @scheduler.advance(0.5) } }

    assert_equal 3, calls
  end

  # --- argument validation ---

  def test_after_requires_a_block
    assert_raises(ArgumentError) { @scheduler.after(0.5) }
  end

  def test_every_requires_a_block
    assert_raises(ArgumentError) { @scheduler.every(0.5) }
  end

  def test_zero_interval_is_rejected
    assert_raises(ArgumentError) { @scheduler.after(0) { nil } }
  end

  def test_negative_interval_is_rejected
    assert_raises(ArgumentError) { @scheduler.every(-1.0) { nil } }
  end

  # --- bookkeeping ---

  def test_count_reflects_registered_timers
    assert_equal 0, @scheduler.count

    @scheduler.after(0.5) { nil }
    @scheduler.every(0.5) { nil }

    assert_equal 2, @scheduler.count
  end

  def test_advance_with_no_timers_is_a_no_op
    @scheduler.advance(1.0)

    assert_equal 0, @scheduler.count
  end

  def test_timer_exposes_its_interval
    assert_in_delta 0.5, @scheduler.after(0.5) { nil }.interval
  end
end

class TestSchedulingConcern < Minitest::Test
  class Widget
    include Thaum::Sigil
  end

  class Box
    include Thaum::Octagram
  end

  class Shell
    include Thaum::App
  end

  def test_sigil_can_schedule
    fired = false
    widget = Widget.new
    widget.after(0.5) { fired = true }
    widget.thaum_advance_timers(0.5)

    assert fired
  end

  def test_octagram_can_schedule
    fired = false
    box = Box.new
    box.every(0.5) { fired = true }
    box.thaum_advance_timers(0.5)

    assert fired
  end

  def test_app_can_schedule
    fired = false
    shell = Shell.new
    shell.after(0.5) { fired = true }
    shell.thaum_advance_timers(0.5)

    assert fired
  end

  def test_scheduler_is_memoized_per_instance
    widget = Widget.new

    assert_same widget.scheduler, widget.scheduler
  end

  def test_schedulers_are_not_shared_between_instances
    refute_same Widget.new.scheduler, Widget.new.scheduler
  end

  def test_advance_timers_without_any_scheduled_is_a_no_op
    assert_nil Widget.new.thaum_advance_timers(1.0)
  end

  def test_after_returns_the_timer
    assert_kind_of Thaum::Timer, Widget.new.after(0.5) { nil }
  end
end
