# frozen_string_literal: true

module Thaum
  # Recursive walk over a Layout subtree. Yields every direct or transitive
  # child of `node`, in declaration order. Callers filter by class.
  module Tree
    module_function

    def walk(node, &block)
      (node.thaum_subtree_children || []).each do |child|
        block.call(child)
        walk(child, &block) if child.respond_to?(:thaum_subtree_children)
      end
    end

    # The drawable nodes under root, in paint order: each Octagram (its
    # background) before its children, and a later sibling after an
    # earlier one, so later nodes draw on top. Yields root itself first
    # when it is an Octagram. Painter draws in this order and HitTest takes
    # the last Sigil that contains the point, so the two agree on which
    # Sigil is on top. The modal is outside this order: Painter draws it
    # last and Dispatch hit-tests it before the tree.
    def draw_walk(root, &block)
      block.call(root) if root.is_a?(Octagram)
      walk(root) { |node| block.call(node) if node.is_a?(Sigil) || node.is_a?(Octagram) }
    end

    # Every node under root, as an identity Set.
    def nodes(root)
      set = Set.new.compare_by_identity
      walk(root) { |n| set << n }
      set
    end

    # Like walk, for walks that run user callbacks (tick, update), any of
    # which may repartition. Visits the tree as it stood when the walk
    # began, skipping any node removed from `root`'s tree since; nodes
    # mounted mid-walk are not visited. `generation_of` is whatever counts
    # repartitions of root's tree: the App, for an overlay's tree.
    def walk_mounted(root, generation_of: root)
      live = { clock: generation_of, generation: generation_of.thaum_tree_generation, nodes: nil }
      snapshot(root).each do |node|
        yield node if still_mounted?(root, node, live)
      end
    end

    def snapshot(root)
      nodes = []
      walk(root) { |n| nodes << n }
      nodes
    end

    # live[:nodes] stays nil until a repartition bumps the generation; the
    # live set is then rebuilt once per change, not once per node.
    def still_mounted?(root, node, live)
      unless live[:clock].thaum_tree_generation == live[:generation]
        live[:generation] = live[:clock].thaum_tree_generation
        live[:nodes] = Set.new.compare_by_identity
        walk(root) { |n| live[:nodes] << n }
      end
      live[:nodes].nil? || live[:nodes].include?(node)
    end

    private_class_method :snapshot, :still_mounted?
  end
end
