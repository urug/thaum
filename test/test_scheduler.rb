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

  # --- order ---

  def test_timers_due_in_one_advance_fire_in_the_order_they_were_scheduled
    order = []
    @scheduler.after(0.2) { order << :first }
    @scheduler.after(0.1) { order << :second }
    @scheduler.every(0.05) { order << :third }
    @scheduler.advance(0.2)

    assert_equal %i[first second third], order, "schedule order, not deadline order"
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

  # --- tick time: a delta that began before the timer counts from it ---

  def test_a_tick_counts_only_from_when_the_timer_was_scheduled
    @scheduler.after(0.1, at: 10.09, &counting)
    @scheduler.advance(0.1, 10.1)

    assert_equal 0, @fired

    @scheduler.advance(0.1, 10.2)

    assert_equal 1, @fired
  end

  def test_a_timer_scheduled_at_the_ticks_own_time_counts_none_of_it
    @scheduler.after(0.1, at: 10.0, &counting)
    @scheduler.advance(0.1, 10.0)
    @scheduler.advance(0.05, 10.05)

    assert_equal 0, @fired
  end

  # Tick times that add up deltas drift from the deltas: 0.5 + 0.1 - 0.5
  # is 0.09999999999999998, which must still count as the whole 0.1.
  def test_rounding_noise_in_tick_times_still_counts_the_whole_delta
    @scheduler.after(0.1, at: 0.5, &counting)
    @scheduler.advance(0.1, 0.5 + 0.1)

    assert_equal 1, @fired
  end

  # A partial first delta that reaches the deadline but for rounding:
  # 100.25 - 100.15 is 0.09999999999999432.
  def test_rounding_noise_in_a_partial_first_delta_still_reaches_the_deadline
    @scheduler.after(0.1, at: 100.15, &counting)
    @scheduler.advance(0.125, 100.25)

    assert_equal 1, @fired
  end

  def test_start_at_moves_an_unstarted_timer_later_but_never_earlier
    @scheduler.after(0.1, at: 10.0, &counting)
    @scheduler.start_at(10.05)
    @scheduler.start_at(9.0)
    @scheduler.advance(0.1, 10.1)

    assert_equal 0, @fired

    @scheduler.advance(0.1, 10.2)

    assert_equal 1, @fired
  end

  def test_start_at_leaves_a_timer_that_is_already_counting
    @scheduler.every(0.1, at: 10.0, &counting)
    @scheduler.advance(0.05, 10.05)
    @scheduler.start_at(10.08)
    @scheduler.advance(0.05, 10.1)

    assert_equal 1, @fired
  end
end

class TestSchedulingConcern < Minitest::Test
  class Leaf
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
    leaf = Leaf.new
    leaf.after(0.5) { fired = true }
    leaf.thaum_advance_timers(0.5)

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
    leaf = Leaf.new

    assert_same leaf.scheduler, leaf.scheduler
  end

  def test_schedulers_are_not_shared_between_instances
    refute_same Leaf.new.scheduler, Leaf.new.scheduler
  end

  def test_advance_timers_without_any_scheduled_is_a_no_op
    assert_nil Leaf.new.thaum_advance_timers(1.0)
  end

  def test_after_returns_the_timer
    assert_kind_of Thaum::Timer, Leaf.new.after(0.5) { nil }
  end
end
