# frozen_string_literal: true

module Thaum
  module Concerns
    # Bookkeeping walks over a Layout's existing partition tree
    # (@subtree_children). Layout#repartition uses them to diff a subtree
    # before and after re-partitioning and to resync the App afterwards.
    module TreeIndex
      # Rebuild leaf bookkeeping without re-running partition, recording the
      # same thing run_partition does: one @leaf_sigils array shared by the
      # whole tree, and each node's @subtree_leaves slice of it. Called on
      # the App after a nested subtree re-partitions, so the App's leaf list
      # and every ancestor's subtree_leaves pick up the new leaves.
      def reindex_leaves(collector = [])
        start = collector.size
        @leaf_sigils = collector
        (@subtree_children || []).each do |child|
          # Non-Sigil children are always Layouts (see Layout#place_child).
          child.is_a?(Sigil) ? collector << child : child.reindex_leaves(collector)
        end
        @subtree_leaves = collector[start..]
        collector
      end

      # Re-run partition for this subtree. If it raises, the error is logged,
      # every Layout in the subtree gets its previous tree and rect back
      # (children that already re-partitioned included), each Sigil its
      # previous rect, and nil is returned.
      def partition_or_restore(rect)
        layouts = [self]
        sigils  = []
        Tree.walk(self) { |n| n.is_a?(Sigil) ? sigils << n : layouts << n }
        saved = [layouts.map(&:partition_state), sigils.map(&:rect)]
        result = Thaum.safe_invoke("#{self.class}#partition") { run_partition(rect:, collector: []) }
        return result if result

        layouts.zip(saved[0]) { |layout, state| layout.partition_state = state }
        sigils.zip(saved[1]) { |sigil, r| sigil.rect = r }
        nil
      end

      # Walk this subtree and collect every Octagram node (excluding self).
      def collect_octagrams
        result = []
        (@subtree_children || []).each do |child|
          if child.is_a?(Octagram)
            result << child
            result.concat(child.collect_octagrams)
          elsif child.respond_to?(:collect_octagrams)
            result.concat(child.collect_octagrams)
          end
        end
        result
      end

      # Framework-internal: the partition bookkeeping partition_or_restore saves.
      def partition_state = [@rect, @leaf_sigils, @child_layouts, @subtree_children, @subtree_leaves]

      def partition_state=(state)
        @rect, @leaf_sigils, @child_layouts, @subtree_children, @subtree_leaves = state
      end
    end
  end
end
