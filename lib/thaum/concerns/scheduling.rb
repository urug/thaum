# frozen_string_literal: true

module Thaum
  module Concerns
    # Included by App, Sigil and Octagram.
    # Timer scheduling for Apps, Sigils, and Octagrams.
    #
    #   timer = after(2.0) { hide }
    #   timer = every(0.5) { self.blink = !blink }
    #   timer.cancel
    #
    # Timers advance from the tick dispatch path, so they only run while the
    # app is running and ticking, and their resolution is bounded by the tick
    # interval. Unmounting a node — removing it from the layout tree by
    # `repartition` (which resize and resume also run), or hiding or
    # replacing it as a modal — cancels all of its timers right after its
    # `on_unmount`, so timers scheduled in `on_mount` don't pile up across
    # remounts. Schedule recurring timers in `on_mount`: one scheduled
    # elsewhere (e.g. `initialize`) is cancelled at the first unmount and
    # nothing recreates it.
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
      def thaum_advance_timers(delta) = @scheduler&.advance(delta)

      # Framework-internal: called on unmount, after this node's
      # `on_unmount`, so an `on_unmount` that skips `super` or raises cannot
      # leak a node's timers.
      def thaum_cancel_timers = @scheduler&.cancel_all
    end
  end
end
