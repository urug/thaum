# frozen_string_literal: true

module Thaum
  module Concerns
    # Timer scheduling for Apps, Sigils, and Octagrams.
    #
    #   timer = after(2.0) { hide }
    #   timer = every(0.5) { self.blink = !blink }
    #   timer.cancel
    #
    # Timers advance from the tick dispatch path, so they only run while the
    # app is running and ticking, and their resolution is bounded by the tick
    # interval. A node removed from the layout tree by `repartition` stops
    # being walked, so its timers go quiet and are collected with it — there
    # is nothing to unregister.
    module Scheduling
      def scheduler = (@scheduler ||= Scheduler.new(owner: self))

      # Run the block once, `seconds` from now. Returns a {Timer}.
      def after(seconds, &) = scheduler.after(seconds, &)

      # Run the block every `seconds`. Returns a {Timer}; keep it to cancel.
      def every(seconds, &) = scheduler.every(seconds, &)

      # Framework-internal: called from tick dispatch, before this node's
      # `on_tick`, so overriding `on_tick` without `super` cannot stop a
      # node's own timers. Skips building a Scheduler for nodes that never
      # scheduled anything.
      def advance_timers(delta) = @scheduler&.advance(delta)
    end
  end
end
