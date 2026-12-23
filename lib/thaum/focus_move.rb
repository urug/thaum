# frozen_string_literal: true

module Thaum
  # Framework-internal, not public API: which Sigil an arrow key moves focus
  # to inside a focus group. Apps move focus with Octagram#move_focus or
  # App#move_focus. Pure: it reads the tree and moves nothing.
  #
  # The group's recorded partition (Layout#thaum_partition_shape) becomes a
  # navigation tree. A vertical split is a :rows node and a horizontal one a
  # :cols node, with one child per region. A plain Octagram is transparent:
  # it is replaced by its own shape. An Octagram that defines focus_order
  # (the group itself included) is a :rows node over that order, so ↑/↓ step
  # through the list and ←/→ pass through it to the splits around it; but
  # when the focused Sigil is inside that Octagram and not in its order (a
  # Sigil disabled while focused, which validation drops from the order), the
  # Octagram is transparent instead, so arrows still move from there. In
  # such an order a nested focus group's Sigils count as that one group, at
  # its first place. A nested focus group is walked like a plain Octagram: the inner group saw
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
        axis, step = MOVES[validate_direction!(direction)]
        path = path_to(octagram_node(group, from), from)
        path && walk_up(path, axis, step)
      end

      # True for the plain arrows a focus group moves focus with: :up, :down,
      # :left, :right with no Ctrl, Alt or Shift.
      def arrow?(event)
        MOVES.key?(event.key) && !event.ctrl? && !event.alt? && !event.shift?
      end

      # `direction`, or ArgumentError unless it is :up, :down, :left or :right.
      def validate_direction!(direction)
        return direction if MOVES.key?(direction)

        raise ArgumentError, "direction must be one of #{MOVES.keys.inspect}, got #{direction.inspect}"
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

      def octagram_node(octagram, from)
        order = octagram.focus_order
        if order && !stranded?(octagram, order, from)
          return Node.new(axis: :rows, children: units(octagram, order, from))
        end

        items = octagram.thaum_partition_shape.map { |item| item_node(item, from) }
        items.one? ? items.first : Node.new(axis: :rows, children: items)
      end

      # The order with each nested focus group's Sigils as that one group,
      # in its own navigation, where it first appears: an arrow at the inner
      # group's edge then leaves it instead of re-entering it.
      def units(octagram, order, from)
        order.map { |sigil| unit_of(sigil, octagram) }.uniq(&:object_id).map do |unit|
          unit.is_a?(Octagram) ? octagram_node(unit, from) : unit
        end
      end

      # The outermost focus group strictly inside `octagram` holding `sigil`,
      # else `sigil`.
      def unit_of(sigil, octagram)
        unit = sigil
        node = sigil.thaum_handler_parent
        while node.is_a?(Octagram) && !node.equal?(octagram)
          unit = node if node.focus_group?
          node = node.thaum_handler_parent
        end
        node.equal?(octagram) ? unit : sigil
      end

      # `from` is inside `octagram` but missing from its focus_order.
      def stranded?(octagram, order, from)
        order.none? { |sigil| sigil.equal?(from) } &&
          (octagram.thaum_subtree_leaves || []).any? { |leaf| leaf.equal?(from) }
      end

      def item_node(item, from)
        case item
        when PartitionShape
          regions = item.regions.map { |region| region_node(region, from) }
          Node.new(axis: item.axis, children: regions)
        when Octagram then octagram_node(item, from)
        else item
        end
      end

      # A region holds one item, or none when its block returns nil (an
      # empty :rows node, which nothing enters). Several is defensive: no
      # layout the DSL builds today records that, and they would read as a
      # :rows run.
      def region_node(items, from)
        nodes = items.map { |item| item_node(item, from) }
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
