# frozen_string_literal: true

module Thaum
  # Which Sigil an arrow key moves focus to inside a focus group. Pure: it
  # reads the tree and moves nothing.
  #
  # The group's recorded partition (Layout#thaum_partition_shape) becomes a
  # navigation tree. A vertical split is a :rows node and a horizontal one a
  # :cols node, with one child per region. A plain Octagram is transparent:
  # it is replaced by its own shape. An Octagram that defines focus_order
  # (the group itself included) is a :rows node over that order, so ↑/↓ step
  # through the list and ←/→ pass through it to the splits around it. A
  # nested focus group is walked like a plain Octagram: the inner group saw
  # the arrow first and found nothing in that direction. A focus_order on an
  # ancestor of the group is never read.
  #
  # From the focused leaf, the walk goes up to the nearest node on the
  # arrow's axis with a child in that direction that holds a focusable leaf,
  # and enters it. Nothing there (no wrap) answers nil.
  module FocusMove
    # Direction => [axis it moves along, step along that axis].
    MOVES = { up: [:rows, -1], down: [:rows, 1], left: [:cols, -1], right: [:cols, 1] }.freeze

    # One level of the navigation tree.
    Node = Data.define(:axis, :children)
    private_constant :MOVES, :Node

    class << self
      # The Sigil an arrow in `direction` (:up, :down, :left, :right) moves
      # to from `from` inside `group`, or nil when `from` isn't in the group
      # or nothing focusable lies that way.
      def target(group:, from:, direction:)
        axis, step = MOVES.fetch(direction) do
          raise ArgumentError, "direction must be one of #{MOVES.keys.inspect}, got #{direction.inspect}"
        end
        path = path_to(octagram_node(group), from)
        path && walk_up(path, axis, step)
      end

      private

      # Innermost first: the first node on the axis with a focusable child
      # that way is where the arrow goes.
      def walk_up(path, axis, step)
        path.reverse_each do |node, index|
          next unless node.axis == axis

          sibling = siblings_toward(node.children, index, step).find { |child| focusable?(child) }
          return enter(sibling, axis, step) if sibling
        end
        nil
      end

      def octagram_node(octagram)
        order = octagram.focus_order
        return Node.new(axis: :rows, children: order) if order

        items = octagram.thaum_partition_shape.map { |item| item_node(item) }
        items.one? ? items.first : Node.new(axis: :rows, children: items)
      end

      def item_node(item)
        case item
        when PartitionShape
          regions = item.regions.map { |region| region_node(region) }
          Node.new(axis: item.axis, children: regions)
        when Octagram then octagram_node(item)
        else item
        end
      end

      # A region usually holds one item; several (or none) are a :rows run.
      def region_node(items)
        nodes = items.map { |item| item_node(item) }
        nodes.one? ? nodes.first : Node.new(axis: :rows, children: nodes)
      end

      # [[node, index of the child on the way], ...] from the root down to
      # `leaf`, or nil when `leaf` isn't in the tree.
      def path_to(node, leaf)
        return (node.equal?(leaf) ? [] : nil) unless node.is_a?(Node)

        node.children.each_with_index do |child, index|
          rest = path_to(child, leaf)
          return [[node, index], *rest] if rest
        end
        nil
      end

      def siblings_toward(children, index, step)
        step.positive? ? children[(index + 1)..] : children[0...index].reverse
      end

      # A node on the arrow's axis is entered from the near edge; one on the
      # other axis at its first child.
      def enter(node, axis, step)
        return node unless node.is_a?(Node)

        children = node.axis == axis && step.negative? ? node.children.reverse : node.children
        enter(children.find { |child| focusable?(child) }, axis, step)
      end

      def focusable?(node)
        node.is_a?(Node) ? node.children.any? { |child| focusable?(child) } : node.focusable?
      end
    end
  end
end
