# frozen_string_literal: true

module Thaum
  module Concerns
    # Included by App. What waits for the App to settle, and the order it
    # runs in once it has: the stack queue (summons and Overlay ends asked
    # for while the App is busy), and what the hooks of a focus change
    # asked for (see FocusHandoff#focus): repartitions first, then the
    # waiting focus and the stack changes in the order they were asked for.
    module WaitingChanges
      private

      # Framework-internal, from RepartitionGuard once a top-level pass and
      # the passes queued during it have run: the focus that waited for them
      # (see run_what_waited), unless the stack is held for a focus change's
      # own what-waited, which runs it.
      def thaum_after_repartitions
        run_focus_after_pass unless @thaum_holding_stack
      end

      # What the hooks of the change that just ran asked for
      # (`queued_before` is the stack change queued last before it began).
      # Repartitions run first, with the stack queue held so a pass's settle
      # step can't open a summon ahead of a focus asked for before it. Then
      # the waiting focus, a change of its own whose hooks can ask again,
      # and the stack changes, in the order they were asked for. Inside a
      # pass, the repartitions can't run until it ends, nor the stack
      # changes; a waiting focus that has either to wait behind waits for
      # the pass too.
      def run_what_waited(queued_before)
        waiting = @thaum_waiting_focus
        @thaum_waiting_focus = nil
        requests = thaum_keyboard_requests
        run_waiting_repartitions_holding_stack
        # A focus asked for during the passes just run (from the hooks focus
        # repair runs) is later than the one waiting, and replaces it.
        waiting = nil unless thaum_keyboard_requests == requests
        run_focus_after_pass
        return thaum_run_stack_queue unless waiting

        sigil, queued = waiting
        after = queued unless queued.equal?(queued_before)
        return run_focus_in_order(sigil, after) unless in_repartition? && (repartitions_waiting? || after)

        # Last one wins, as in the waiting slot; so does a keyboard request
        # made after it is parked (see run_focus_after_pass).
        @thaum_focus_after_pass = [sigil, after, thaum_keyboard_requests]
      end

      # The stack changes queued up to `after` (a queue entry, or nil for
      # none), then the focus of `sigil`, then the rest of the stack queue.
      #
      # Asked for while an outer run is draining the queue up to its own
      # focus (from a hook of a change that one of those stack changes ran),
      # it is later than that focus and the stack changes asked for before
      # it, so it waits for the outer run's focus, then runs in order.
      def run_focus_in_order(sigil, after)
        return @thaum_focus_after_bound = [sigil, after] if @thaum_stack_bound

        thaum_run_stack_queue(through: after) if after
        nested = @thaum_focus_after_bound
        @thaum_focus_after_bound = nil
        focus(sigil)
        return run_focus_in_order(*nested) if nested

        thaum_run_stack_queue
      end

      def thaum_focus_parked = @thaum_focus_after_pass

      def thaum_restore_focus_parked(parked)
        @thaum_focus_after_pass = parked
      end

      def run_focus_after_pass
        return if in_repartition? || @thaum_focus_after_pass.nil?

        sigil, after, requests = @thaum_focus_after_pass
        @thaum_focus_after_pass = nil
        # A focus asked for since it was parked (an on_mount or on_blur in a
        # queued pass) is later, and replaces it; the stack changes still run.
        return thaum_run_stack_queue unless thaum_keyboard_requests == requests

        run_focus_in_order(sigil, after)
      end

      def in_repartition? = !!(@repartitioning || @draining_repartitions)

      def repartitions_waiting? = !@deferred_repartitions.nil? && !@deferred_repartitions.empty?

      # Restores the hold it found: focus repair in a waiting pass runs a
      # change whose what-waited comes back here while the outer hold is on.
      def run_waiting_repartitions_holding_stack
        held = @thaum_holding_stack
        @thaum_holding_stack = true
        thaum_run_waiting_repartitions
      ensure
        @thaum_holding_stack = held
      end

      # Run `change` now if the App is settled, or else queue it. Queued
      # changes run in order once the App settles; each checks the stack
      # again when it runs. `label` names it in the log if it raises then.
      def thaum_stack_change(label, &change)
        return change.call unless thaum_stack_busy?

        (@thaum_stack_queue ||= []) << [label, change]
        thaum_after_decree(:thaum_stack_queue) { thaum_run_stack_queue } if @in_on_decree
        nil
      end

      def thaum_stack_busy?
        @thaum_stack_depth.to_i.positive? || @repartitioning || @in_on_decree || @thaum_first_mount ||
          @thaum_changing_focus || @thaum_holding_stack
      end

      # A queued change's error is its own: logged, not raised out of the
      # unrelated call that happens to drain the queue, and the changes
      # after it still run. During the startup drain (and the drains nested
      # in it) an error raises instead. With `through`, a queued entry (see
      # thaum_last_stack_change), this drain and every drain nested in it
      # (a summon's) stop once that entry has run; nothing runs if it
      # already has.
      def thaum_run_stack_queue(through: nil)
        return run_stack_queue_through(through) if through

        until thaum_stack_busy? || @thaum_stack_queue.nil? || @thaum_stack_queue.empty? || stack_bound_reached?
          label, change = @thaum_stack_queue.shift
          next change.call if @thaum_stack_queue_raises

          Thaum.safe_invoke("#{label} (queued)", &change)
        end
      end

      def run_stack_queue_through(entry)
        return unless stack_queued?(entry)

        outer = @thaum_stack_bound
        @thaum_stack_bound = entry
        begin
          thaum_run_stack_queue
        ensure
          @thaum_stack_bound = outer
        end
      end

      def stack_bound_reached? = !@thaum_stack_bound.nil? && !stack_queued?(@thaum_stack_bound)

      def stack_queued?(entry) = !@thaum_stack_queue.nil? && @thaum_stack_queue.any? { |queued| queued.equal?(entry) }

      # The stack change queued last, or nil when none is waiting: a marker
      # for thaum_run_stack_queue(through:).
      def thaum_last_stack_change = @thaum_stack_queue&.last
    end
  end
end
