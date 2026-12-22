# frozen_string_literal: true

module Thaum
  # Holds the Timers belonging to one App, Sigil, or Octagram and advances
  # them by tick deltas. One Scheduler per node, built lazily by
  # {Concerns::Scheduling}.
  #
  # Timers run on the main thread from the tick dispatch path — there is no
  # timer thread and nothing is pushed onto the run loop's queue — so
  # resolution is bounded by the tick interval (`Thaum.run(tick:)`).
  class Scheduler
    def initialize(owner: nil)
      @label  = owner ? "#{owner.class}#timer" : "Timer"
      @timers = []
    end

    # Run the block once, `seconds` from now. Returns the Timer.
    def after(seconds, &block) = schedule(seconds, repeating: false, block: block)

    # Run the block every `seconds`. Returns the Timer; keep it to cancel.
    def every(seconds, &block) = schedule(seconds, repeating: true, block: block)

    # Live timer count.
    def count = @timers.size

    # Cancel and drop every timer. Called by the framework when the owning
    # node unmounts; any Timer an app still holds reports `cancelled?`.
    # Safe from inside a timer callback: {#advance} iterates a snapshot and
    # skips cancelled timers. A timer scheduled afterwards survives, but only
    # a remounted node can schedule one: {Concerns::Scheduling} refuses
    # timers on a node that has unmounted, its own on_unmount included.
    def cancel_all
      @timers.each(&:cancel)
      @timers.clear
      nil
    end

    # Advance every live timer, then drop the ones that retired or were
    # cancelled. Iterates a snapshot so a callback may schedule new timers
    # (they first advance on the *next* call) or cancel any timer,
    # including itself, without disturbing this pass.
    def advance(delta)
      return if @timers.empty?

      @timers.dup.each { |timer| timer.advance(delta) }
      @timers.select!(&:live?)
      nil
    end

    private

    def schedule(seconds, repeating:, block:)
      raise ArgumentError, "#{repeating ? :every : :after} requires a block" unless block
      raise ArgumentError, "interval must be a positive number, got #{seconds.inspect}" unless positive?(seconds)

      timer = Timer.new(interval: seconds.to_f, repeating: repeating, callback: block, label: @label)
      @timers << timer
      timer
    end

    def positive?(seconds) = seconds.is_a?(Numeric) && seconds.positive?
  end
end
