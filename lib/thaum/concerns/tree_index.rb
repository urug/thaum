# frozen_string_literal: true

module Thaum
  module Concerns
    # Included by Layout (and so App and Octagram).
    # Bookkeeping walks over a Layout's existing partition tree
    # (@subtree_children). Layout#repartition uses them to diff a subtree
    # before and after re-partitioning and to resync the App afterwards.
    module TreeIndex
      # The root of the tree this Layout is laid out in (today always the
      # App); nil before it is wired and once it leaves the tree. The App
      # is its own root.
      attr_accessor :thaum_root

      # Wire a nested plain Layout: remember the App it is in (an Octagram
      # uses thaum_app), its root and its enclosing dispatch scope (the
      # innermost Octagram, or the App), then wire its children to that scope.
      def thaum_wire_plain_layout(handler_parent:, app:, root:)
        @thaum_layout_app   = app
        @thaum_layout_scope = handler_parent
        @thaum_root         = root
        thaum_wire_handler_parents(handler_parent:, app:, root:)
      end

      # The App this node repartitions under: itself, an Octagram's
      # thaum_app, or the App a plain Layout was wired into.
      def thaum_repartition_app = thaum_app_ref || (is_a?(Octagram) ? @thaum_app : @thaum_layout_app)

      # A plain Layout removed from the tree (alone or with an enclosing
      # Octagram) is not detached itself; it is just no longer reachable
      # from its root.
      def thaum_removed_plain_layout?(root)
        return false if root.nil? || root.equal?(self) || is_a?(Octagram)

        !Tree.nodes(root).include?(self)
      end

      # A plain Layout is transparent: its children's handler parent is its
      # own scope, not itself.
      def thaum_child_handler_parent
        plain = !thaum_app_ref && !is_a?(Octagram)
        (plain && @thaum_layout_scope) || self
      end

      # Of the leaves and Octagrams that left this subtree, the ones that
      # left the root's tree. One that moved into another subtree (a sibling
      # Octagram took it) is still in the tree and stays mounted.
      def thaum_left_tree(root, leaves, octagrams)
        return [leaves, octagrams] if root.nil? || root.equal?(self) || (leaves.empty? && octagrams.empty?)

        live = Tree.nodes(root)
        [leaves.reject { |n| live.include?(n) }, octagrams.reject { |n| live.include?(n) }]
      end

      # Rebuild leaf bookkeeping without re-running partition, recording the
      # same thing thaum_run_partition does: one @leaf_sigils array shared by the
      # whole tree, and each node's @subtree_leaves slice of it. Called on
      # the root after a nested subtree re-partitions, so the root's leaf
      # list and every ancestor's thaum_subtree_leaves pick up the new leaves.
      def thaum_reindex_leaves(collector = [])
        start = collector.size
        @leaf_sigils = collector
        (@subtree_children || []).each do |child|
          # Non-Sigil children are always Layouts (see Layout#place_child).
          child.is_a?(Sigil) ? collector << child : child.thaum_reindex_leaves(collector)
        end
        @subtree_leaves = collector[start..]
        collector
      end

      # Re-run partition for this subtree. If it raises, the error is logged,
      # every Layout in the subtree gets its previous tree and rect back
      # (children that already re-partitioned included), each Sigil its
      # previous rect, and nil is returned.
      def thaum_partition_or_restore(rect)
        layouts = [self]
        sigils  = []
        Tree.walk(self) { |n| n.is_a?(Sigil) ? sigils << n : layouts << n }
        saved = [layouts.map(&:thaum_partition_state), sigils.map(&:rect)]
        result = Thaum.safe_invoke("#{self.class}#partition") { thaum_run_partition(rect:, collector: []) }
        return result if result

        layouts.zip(saved[0]) { |layout, state| layout.thaum_partition_state = state }
        sigils.zip(saved[1]) { |sigil, r| sigil.rect = r }
        nil
      end

      # Walk this subtree and collect every Octagram node (excluding self).
      def thaum_collect_octagrams
        result = []
        (@subtree_children || []).each do |child|
          if child.is_a?(Octagram)
            result << child
            result.concat(child.thaum_collect_octagrams)
          elsif child.respond_to?(:thaum_collect_octagrams)
            result.concat(child.thaum_collect_octagrams)
          end
        end
        result
      end

      # Framework-internal: the partition bookkeeping thaum_partition_or_restore saves.
      def thaum_partition_state = [@rect, @leaf_sigils, @child_layouts, @subtree_children, @subtree_leaves]

      def thaum_partition_state=(state)
        @rect, @leaf_sigils, @child_layouts, @subtree_children, @subtree_leaves = state
      end
    end
  end
end
