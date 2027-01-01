# frozen_string_literal: true

module Thaum
  module Concerns
    # RepartitionGuard's constants, kept out of it: it is included in every
    # App, Octagram and Codex class, so a constant inside it would hide a
    # user's top-level constant of the same name there. See
    # test/test_mixin_constants.rb.
    module RepartitionGuardInternals
      # Deferred passes drained after one top-level pass before the rest are
      # dropped: an on_mount that always repartitions (with a partition that
      # builds fresh nodes) would otherwise never settle.
      MAX_DEFERRED_PASSES = 32
    end
    private_constant :RepartitionGuardInternals

    # Included by Layout (and so App and Octagram).
    # Serializes repartitions within one App (or root Layout): a repartition
    # requested while another is running — from on_mount, on_unmount,
    # on_focus — is queued and run once the running one finishes, so every
    # pass diffs a settled tree. Also counts passes, so a walk that runs
    # user callbacks can tell the tree changed under it (Tree.walk_mounted).
    module RepartitionGuard
      # Bumped on every repartition pass in this App (or root Layout).
      def thaum_tree_generation = @tree_generation || 0

      # Framework-internal: whether a repartition of `node` is queued here,
      # waiting for a running pass or focus change.
      def thaum_repartition_deferred?(node) = !@deferred_repartitions.nil? && @deferred_repartitions.key?(node)

      protected

      # Run `pass` for `node` now, then any repartitions requested during
      # it; or, when a pass is already running here, or a focus change is
      # running its hooks (Concerns::FocusHandoff#focus), queue `node` (with
      # the explicit rect it asked for, if any) for later. `pass` returns
      # false when it was abandoned (its partition raised and was rolled
      # back).
      def serialize_repartition(node, rect, &pass)
        return defer_repartition(node, rect) if @repartitioning || @thaum_changing_focus

        queued_before = @deferred_repartitions&.dup
        parked_before = thaum_focus_parked
        begin
          @repartitioning = true
          @tree_generation = thaum_tree_generation + 1
          completed = pass.call
        rescue StandardError
          drop_repartitions_queued_since(queued_before)
          thaum_restore_focus_parked(parked_before)
          raise
        ensure
          @repartitioning = false
        end
        unless completed
          drop_repartitions_queued_since(queued_before)
          thaum_restore_focus_parked(parked_before)
        end
        # A deferred pass runs inside the drain below; it must not start a
        # drain of its own, or each pass nests one level deeper.
        return if @draining_repartitions

        run_deferred_repartitions
        thaum_after_repartitions
        thaum_repartitions_settled
      end

      private

      # Run the repartitions that waited for a focus change, unless a pass
      # or a drain is running, which runs them itself.
      def thaum_run_waiting_repartitions
        return if @repartitioning || @draining_repartitions || @deferred_repartitions.nil? ||
                  @deferred_repartitions.empty?

        run_deferred_repartitions
        thaum_after_repartitions
        thaum_repartitions_settled
      end

      # Called once a top-level pass and every pass queued during it have
      # run, before thaum_repartitions_settled. Concerns::FocusHandoff
      # overrides it on the App to run a focus that waited behind them.
      def thaum_after_repartitions; end

      # The focus waiting for the passes to end (see
      # thaum_after_repartitions), and putting back what it was before a
      # pass that failed: a focus parked during that pass waited behind the
      # requests it drops, and goes with them. Concerns::WaitingChanges
      # overrides both on the App.
      def thaum_focus_parked = nil
      def thaum_restore_focus_parked(_parked); end

      # Called once a top-level pass and every pass queued during it have
      # run. Concerns::OverlayStack overrides it on the App.
      def thaum_repartitions_settled; end

      # Requests made during a failed pass are not replayed later; ones
      # queued before it (by an earlier pass) still run.
      def drop_repartitions_queued_since(queued_before)
        @deferred_repartitions&.keep_if { |n, _| queued_before&.key?(n) }
      end

      # One entry per node; an explicit rect survives a later plain request.
      def defer_repartition(node, rect)
        @deferred_repartitions ||= {}.compare_by_identity
        @deferred_repartitions[node] = rect || @deferred_repartitions[node]
        nil
      end

      def run_deferred_repartitions
        @draining_repartitions = true
        passes = 0
        max_passes = RepartitionGuardInternals::MAX_DEFERRED_PASSES
        while (entry = @deferred_repartitions&.shift)
          node, rect = entry
          next drop_deferred_repartitions(node) if (passes += 1) > max_passes

          # A queued pass's error is its own: logged, not raised out of the
          # unrelated call that happens to drain the queue.
          Thaum.safe_invoke("#{node.class}#repartition (queued)") { node.repartition(rect:) }
          # A Codex announces a turn whose pass waited here.
          node.thaum_after_deferred_pass if node.respond_to?(:thaum_after_deferred_pass)
        end
      ensure
        @draining_repartitions = false
      end

      def drop_deferred_repartitions(node)
        @deferred_repartitions.clear
        max_passes = RepartitionGuardInternals::MAX_DEFERRED_PASSES
        Thaum.warn_internal("dropped deferred repartitions after #{max_passes} passes " \
                            "(last: #{node.class}#repartition); does an on_mount always repartition?",
                            level: :error)
      end
    end
  end
end
