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
    # A timer runs only while its node is in the tree. A node that has left
    # it (detached by a repartition or the end of its overlay, or inside its
    # own `on_unmount`) schedules nothing: `after` / `every` warn and return
    # a cancelled Timer, which would otherwise sit frozen and run if the node
    # came back. A node that is not yet mounted may schedule, whether it has
    # never mounted or is back in a tree and about to (as when a parent
    # Octagram's `on_mount`, which runs first, schedules on it); its timers
    # start when it mounts. An App schedules until it shuts down: from its
    # own `on_unmount` on (Runtime::Loop#shutdown), nothing ticks again, so
    # `after` / `every` warn and return a cancelled Timer there too, and its
    # timers are cancelled once that `on_unmount` returns.
    #
    # Nothing schedules from a `render` (any node's, while the App paints):
    # `after` / `every` warn and return a cancelled Timer, since a frame
    # happens an unpredictable number of times.
    #
    # Nothing schedules off the main thread, the one running the App's loop
    # (an Action's pool thread, say): `after` / `every` warn and return a
    # cancelled Timer, since a tick on the main thread advances and cancels
    # the same timers. An Action that wants something done later emits an
    # Event, and the handler that receives it schedules. A node with no App
    # (never attached, or an App whose loop has not started) is not
    # checked: nothing ticks its timers until the main thread mounts it.
    module Scheduling
      def scheduler = (@scheduler ||= Scheduler.new(owner: self))

      # Run the block once, `seconds` from now. Returns a {Timer}.
      def after(seconds, &block)
        return thaum_refuse_timer(:after, seconds, block, thaum_thread_refusal) if thaum_off_main_thread?
        return thaum_refuse_timer(:after, seconds, block, thaum_render_refusal) if thaum_painting_now?
        return scheduler.thaum_schedule(seconds, repeating: false, at: thaum_tick_time, &block) unless thaum_left_tree?

        thaum_refuse_timer(:after, seconds, block)
      end

      # Run the block every `seconds`. Returns a {Timer}; keep it to cancel.
      def every(seconds, &block)
        return thaum_refuse_timer(:every, seconds, block, thaum_thread_refusal) if thaum_off_main_thread?
        return thaum_refuse_timer(:every, seconds, block, thaum_render_refusal) if thaum_painting_now?
        return scheduler.thaum_schedule(seconds, repeating: true, at: thaum_tick_time, &block) unless thaum_left_tree?

        thaum_refuse_timer(:every, seconds, block)
      end

      # Framework-internal: called from tick dispatch, before this node's
      # `on_tick`, so overriding `on_tick` without `super` cannot stop a
      # node's own timers. Skips building a Scheduler for nodes that never
      # scheduled anything. `time` is the tick's, so a timer scheduled
      # partway through the tick's delta counts only the rest of it.
      def thaum_advance_timers(delta, time = nil) = @scheduler&.advance(delta, time)

      # Framework-internal: called as the node mounts (Lifecycle.mount, and
      # Runtime::Loop for the App), so timers it was given before then
      # count from the mount.
      def thaum_start_timers = @scheduler&.start_at(thaum_tick_time)

      # Framework-internal: called on unmount, after this node's
      # `on_unmount`, so an `on_unmount` that skips `super` or raises cannot
      # leak a node's timers.
      def thaum_cancel_timers = @scheduler&.cancel_all

      private

      # Refused while the framework is unmounting the node (its on_unmount
      # and reset_pointer_state included), and once it is detached. Detached
      # is false, not nil: nil is a node that has not mounted yet (and an
      # App, which Lifecycle never mounts). A node that unmounted but is attached again
      # (thaum_app set) is back in a tree and waiting to mount. Read as ivars
      # because App has no accessors.
      def thaum_left_tree?
        Lifecycle.unmounting?(self) || (@thaum_mounted == false && @thaum_app.nil?)
      end

      # The App whose loop advances this node's timers: the one it is
      # attached to. App overrides it with itself.
      def thaum_timer_app = @thaum_app

      # The App's loop records its main thread when it starts; any other
      # thread would race the tick that advances and cancels these timers.
      def thaum_off_main_thread?
        main = thaum_timer_app&.thaum_main_thread
        !main.nil? && !main.equal?(Thread.current)
      end

      # The tick time now, on the clock TickEvent#time is read from; nil
      # with no App or before its loop starts.
      def thaum_tick_time = thaum_timer_app&.thaum_tick_time

      def thaum_thread_refusal = "called off the main thread (emit an Event and schedule from its handler)"

      # Why a refused timer was refused, for the warning. App overrides it.
      def thaum_timer_refusal = "the node has unmounted (schedule timers in on_mount)"

      # While an App paints, a render schedules nothing, on any node (one
      # with no App yet included): a frame happens an unpredictable number
      # of times. Reads App#thaum_painting's fiber-local mark.
      def thaum_painting_now? = !Thread.current[:thaum_painting].nil?
      def thaum_render_refusal = "called from render, which runs once per frame"

      # Validates as a scheduled timer would, so a missing block or bad
      # interval still raises, then warns and hands back a Timer that is
      # already cancelled and never registered. The warning names only the
      # class and the verb: no user text reaches the log.
      def thaum_refuse_timer(verb, seconds, block, reason = thaum_timer_refusal)
        timer = Scheduler.new.public_send(verb, seconds, &block)
        timer.cancel
        Thaum.warn_internal("#{self.class}##{verb} scheduled nothing: #{reason}", level: :warn)
        timer
      end
    end
  end
end
