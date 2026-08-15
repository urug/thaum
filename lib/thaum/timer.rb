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
  class Timer
    attr_reader :interval

    def initialize(interval:, repeating:, callback:, label: "Timer")
      @interval  = interval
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

    # Framework-internal: called only by {Scheduler#advance}. Returns true
    # while the timer should stay registered.
    def advance(delta)
      return false unless live?

      @remaining -= delta
      return true if @remaining.positive?

      fire
      return retire unless @repeating && live?

      @remaining += @interval
      @remaining = @interval unless @remaining.positive?
      true
    end

    private

    def retire
      @retired = true
      false
    end

    # A raising callback is logged and swallowed, exactly like any other
    # user handler — a recurring timer keeps its schedule.
    def fire = Thaum.safe_invoke(@label) { @callback.call }
  end
end
