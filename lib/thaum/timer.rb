# frozen_string_literal: true

module Thaum
  # A single scheduled callback, advanced by tick deltas rather than wall
  # clock. Built by {Scheduler#after} / {Scheduler#every} — apps hold one
  # only to cancel it.
  #
  # A recurring Timer fires at most once per {#advance}: after a long stall
  # (suspend/resume, a blocking handler) the backlog is dropped rather than
  # replayed, so `every(60) { refresh }` refreshes once, not sixty times.
  # Phase survives the drop — the overshoot carries into the next interval.
  #
  # The first firing never comes early: a Timer that knows the tick time it
  # started at (when it was scheduled, or when its node mounted) counts a
  # tick's delta only from then, so a delta that began before the timer
  # existed is not all spent on it.
  class Timer
    # Seconds of floating-point noise in tick times; far below any tick.
    # Harness times add up deltas, so a timer scheduled at t=0.5 sees the
    # next 0.1 tick at 0.6, and 0.6 - 0.5 is 0.09999999999999998: without
    # this, every(0.1) from an on_mount at 0.5 skips a tick
    # (test_rounding_noise_in_tick_times_still_counts_the_whole_delta, and
    # test/codex/test_requests.rb's hidden-page Ticker).
    SLACK = 1e-9
    private_constant :SLACK

    attr_reader :interval

    def initialize(interval:, repeating:, callback:, label: "Timer", starts_at: nil)
      @interval  = interval
      @starts_at = starts_at
      @counting  = false
      @repeating = repeating
      @callback  = callback
      @label     = label
      @remaining = interval
      @cancelled = false
      @retired   = false
    end

    def repeating? = @repeating
    def cancelled? = @cancelled
    def live? = !@cancelled && !@retired

    # Stop the timer. Safe from inside its own callback, and safe to call
    # more than once.
    def cancel = (@cancelled = true)

    # Framework-internal: called by {Scheduler#start_at} when the node
    # mounts. A timer counts from `time` if that is later than when it was
    # scheduled; one already counting is past caring.
    def thaum_start_at(time)
      @starts_at = time if @starts_at.nil? || time > @starts_at
    end

    # Framework-internal: called only by {Scheduler#advance}, with the
    # tick's delta and, when known, its time. Returns true while the timer
    # should stay registered.
    def advance(delta, time = nil)
      return false unless live?

      delta = counted(delta, time)
      return true unless delta.positive?

      @remaining -= delta
      return true if @remaining.positive?

      fire
      return retire unless @repeating && live?

      @remaining += @interval
      @remaining = @interval unless @remaining.positive?
      true
    end

    private

    # The part of a tick's delta since the timer started: all of it once it
    # is counting, or when either time is unknown. Tick times drift from
    # deltas by a rounding error, so within SLACK of the whole delta counts
    # as all of it, and within SLACK of the time left counts as reaching it.
    def counted(delta, time)
      return delta if @counting || @starts_at.nil? || time.nil?

      since = time - @starts_at
      return 0 unless since > SLACK

      @counting = true
      return delta unless since < delta - SLACK

      (@remaining - since).abs <= SLACK ? @remaining : since
    end

    def retire
      @retired = true
      false
    end

    # A raising callback is logged and swallowed, exactly like any other
    # user handler — a recurring timer keeps its schedule.
    def fire = Thaum.safe_invoke(@label) { @callback.call }
  end
end
