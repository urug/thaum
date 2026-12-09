# frozen_string_literal: true

module Thaum
  module Concerns
    # Serializes repartitions within one App (or root Layout): a repartition
    # requested while another is running — from on_mount, on_unmount,
    # on_focus — is queued and run once the running one finishes, so every
    # pass diffs a settled tree. Also counts passes, so a walk that runs
    # user callbacks can tell the tree changed under it (Tree.walk_mounted).
    module RepartitionGuard
      # Bumped on every repartition pass in this App (or root Layout).
      def tree_generation = @tree_generation || 0

      protected

      # Run `pass` for `node` now, then any repartitions requested during
      # it; or, when a pass is already running here, queue `node` (with the
      # explicit rect it asked for, if any) for later.
      def serialize_repartition(node, rect, &pass)
        return defer_repartition(node, rect) if @repartitioning

        begin
          @repartitioning = true
          @tree_generation = tree_generation + 1
          pass.call
        ensure
          @repartitioning = false
        end
        run_deferred_repartitions
      end

      private

      # One entry per node; a later request replaces an earlier rect.
      def defer_repartition(node, rect)
        @deferred_repartitions ||= {}.compare_by_identity
        @deferred_repartitions[node] = rect
        nil
      end

      def run_deferred_repartitions
        while (entry = @deferred_repartitions&.shift)
          node, rect = entry
          node.repartition(rect:)
        end
      end
    end
  end
end
