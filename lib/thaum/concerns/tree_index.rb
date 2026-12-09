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
    end
  end
end
