# frozen_string_literal: true

module Thaum
  # Recursive walk over a Layout subtree. Yields every direct or transitive
  # child of `node`, in declaration order. Callers filter by class.
  module Tree
    module_function

    def walk(node, &block)
      (node.subtree_children || []).each do |child|
        block.call(child)
        walk(child, &block) if child.respond_to?(:subtree_children)
      end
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
    # mounted mid-walk are not visited.
    def walk_mounted(root)
      live = { generation: root.tree_generation, nodes: nil }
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
      unless root.tree_generation == live[:generation]
        live[:generation] = root.tree_generation
        live[:nodes] = Set.new.compare_by_identity
        walk(root) { |n| live[:nodes] << n }
      end
      live[:nodes].nil? || live[:nodes].include?(node)
    end

    private_class_method :snapshot, :still_mounted?
  end
end
