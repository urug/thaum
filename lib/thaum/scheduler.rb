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
      @owner  = owner
      @label  = owner ? "#{owner.class}#timer" : "Timer"
      @timers = []
    end

    # Run the block once, `seconds` from now. Returns the Timer. A node's
    # Scheduler hands this to the node's own `after`, so it is refused
    # where that is (off the main thread, from render, once unmounted) and
    # counts from the tick time now. `at` is that tick time, for a
    # Scheduler with no owner (see {Timer}).
    def after(seconds, at: nil, &block)
      return @owner.after(seconds, &block) if @owner

      schedule(seconds, repeating: false, at:, block:)
    end

    # Run the block every `seconds`. Returns the Timer; keep it to cancel.
    # A node's Scheduler hands this to the node's `every`, as {#after}.
    def every(seconds, at: nil, &block)
      return @owner.every(seconds, &block) if @owner

      schedule(seconds, repeating: true, at:, block:)
    end

    # Framework-internal: Concerns::Scheduling, once its checks have passed.
    def thaum_schedule(seconds, repeating:, at:, &block) = schedule(seconds, repeating:, at:, block:)

    # Live timer count.
    def count = @timers.size

    # Cancel and drop every timer. Called by the framework when the owning
    # node unmounts; any Timer an app still holds reports `cancelled?`.
    # Safe from inside a timer callback: {#advance} iterates a snapshot and
    # skips cancelled timers. A timer scheduled afterwards survives, but only
    # a node back in a tree can schedule one: {Concerns::Scheduling} refuses
    # timers on a node out of the tree or in its own on_unmount.
    def cancel_all
      @timers.each(&:cancel)
      @timers.clear
      nil
    end

    # Called when the owning node mounts, with the tick time then: timers
    # scheduled before it count from the mount. No-op when the time is
    # unknown.
    def start_at(time)
      return if time.nil?

      @timers.each { |timer| timer.thaum_start_at(time) }
      nil
    end

    # Advance every live timer, then drop the ones that retired or were
    # cancelled. Iterates a snapshot so a callback may schedule new timers
    # (they first advance on the *next* call) or cancel any timer,
    # including itself, without disturbing this pass. `time` is the tick's
    # time, when known: a timer counts only the part of `delta` since it
    # started.
    def advance(delta, time = nil)
      return if @timers.empty?

      @timers.dup.each { |timer| timer.advance(delta, time) }
      @timers.select!(&:live?)
      nil
    end

    private

    def schedule(seconds, repeating:, at:, block:)
      raise ArgumentError, "#{repeating ? :every : :after} requires a block" unless block
      raise ArgumentError, "interval must be a positive number, got #{seconds.inspect}" unless positive?(seconds)

      timer = Timer.new(interval: seconds.to_f, repeating:, callback: block, label: @label, starts_at: at)
      @timers << timer
      timer
    end

    def positive?(seconds) = seconds.is_a?(Numeric) && seconds.positive?
  end
end
