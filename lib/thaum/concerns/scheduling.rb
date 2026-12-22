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
    # `repartition` (which resize and resume also run), or ending the
    # overlay it is in — cancels all of its timers right after its
    # `on_unmount`, so timers scheduled in `on_mount` don't pile up across
    # remounts. Schedule recurring timers in `on_mount`: one scheduled
    # elsewhere (e.g. `initialize`) is cancelled at the first unmount and
    # nothing recreates it.
    #
    # A timer runs only while its node is mounted. A node that has unmounted
    # and not mounted again (from its own `on_unmount` included) schedules
    # nothing: `after` / `every` warn and return a cancelled Timer, which would
    # otherwise sit frozen and run if the node came back. A node that has
    # never mounted may schedule; its timers start when it mounts. An App
    # never unmounts, so it always schedules.
    module Scheduling
      def scheduler = (@scheduler ||= Scheduler.new(owner: self))

      # Run the block once, `seconds` from now. Returns a {Timer}.
      def after(seconds, &block)
        return scheduler.after(seconds, &block) unless thaum_left_tree?

        thaum_refuse_timer(:after, seconds, block)
      end

      # Run the block every `seconds`. Returns a {Timer}; keep it to cancel.
      def every(seconds, &block)
        return scheduler.every(seconds, &block) unless thaum_left_tree?

        thaum_refuse_timer(:every, seconds, block)
      end

      # Framework-internal: called from tick dispatch, before this node's
      # `on_tick`, so overriding `on_tick` without `super` cannot stop a
      # node's own timers. Skips building a Scheduler for nodes that never
      # scheduled anything.
      def thaum_advance_timers(delta) = @scheduler&.advance(delta)

      # Framework-internal: called on unmount, after this node's
      # `on_unmount`, so an `on_unmount` that skips `super` or raises cannot
      # leak a node's timers.
      def thaum_cancel_timers = @scheduler&.cancel_all

      private

      # false, not nil: nil is a node that has not mounted yet (and an App,
      # which never does). Read as an ivar because App has no accessor.
      def thaum_left_tree? = @thaum_mounted == false

      # Validates as a scheduled timer would, so a missing block or bad
      # interval still raises, then warns and hands back a Timer that is
      # already cancelled and never registered. The warning names only the
      # class and the verb: no user text reaches the log.
      def thaum_refuse_timer(verb, seconds, block)
        timer = Scheduler.new(owner: self).public_send(verb, seconds, &block)
        timer.cancel
        Thaum.warn_internal("#{self.class}##{verb} scheduled nothing: the node has unmounted " \
                            "(schedule timers in on_mount)", level: :warn)
        timer
      end
    end
  end
end
