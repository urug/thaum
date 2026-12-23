# frozen_string_literal: true

module Thaum
  module Concerns
    # Included by Layout (and so App and Octagram).
    # Read-only queries over a Layout's partition tree for focus: the Tab
    # order of a subtree, the units of a focus scope, the first and last
    # focusable leaf, and focus_order validation. Reads the tree through
    # Layout's readers (thaum_subtree_children, thaum_subtree_leaves, thaum_child_layouts).
    module FocusTree
      # Override on any Layout node (including App) to specify a Tab traversal
      # order for that subtree. Return an array of leaf Sigils. nil (default)
      # means "use left-to-right leaf order."
      def focus_order = nil

      # Walk this Layout node and every descendant Layout, raising
      # FocusOrderError if any defines a focus_order that does not exactly
      # cover the focusable leaves in its subtree.
      def thaum_validate_focus_order_tree
        validate_focus_order_node
        (thaum_child_layouts || []).each(&:thaum_validate_focus_order_tree)
      end

      # Build the Tab traversal order for this subtree, recursively expanding
      # any nested Layout that itself has focus_order. When no focus_order is
      # defined at any level, this falls through to left-to-right leaf order.
      def thaum_effective_focus_order
        order = focus_order
        return order if order

        result = []
        thaum_layout_subtree_in_order.each do |node|
          if node.is_a?(Sigil)
            result << node if node.focusable?
          else
            result.concat(node.thaum_effective_focus_order)
          end
        end
        result
      end

      # The direct children of this Layout in declaration order: Sigils and
      # Octagrams, the only Members a region holds. Built during partition
      # (see place_child).
      def thaum_layout_subtree_in_order = thaum_subtree_children || []

      # The units of THIS focus scope, for Tab cycling. A focus scope is the
      # root of the layer holding the keyboard (the App or an Overlay) or any
      # Octagram. A unit is either a focusable Sigil or a nested Octagram with
      # something focusable in it, which counts as one unit and is itself a
      # focus scope.
      #
      # Units are ordered by `order`, a list of leaf Sigils (by default this
      # subtree's thaum_effective_focus_order; App Tab passes the App's, so an
      # ancestor's focus_order counts too). Each unit takes the place of the
      # first leaf in `order` that it covers; units `order` doesn't cover
      # follow in declaration order. Validation keeps each Octagram's leaves
      # in one run of every focus_order (ADR 0002), so ranking an Octagram
      # where its first leaf is places its whole run exactly; it is no
      # longer a fallback for an order that interleaves Octagrams.
      def thaum_focus_scope_units(order: thaum_effective_focus_order)
        rank = {}.compare_by_identity
        order.each_with_index { |leaf, i| rank[leaf] ||= i }
        declared_scope_units.each_with_index.sort_by do |unit, i|
          [unit_rank(unit, rank) || order.size, i]
        end.map(&:first)
      end

      # The focusable Sigil Tab lands on entering this scope: its first unit
      # in `order` (its last, for :prev), drilled into while that unit is a
      # nested Octagram. nil when the scope has no focusable unit.
      def thaum_edge_leaf(direction:, order:)
        units = thaum_focus_scope_units(order:)
        edge  = direction == :next ? units.first : units.last
        edge.is_a?(Sigil) ? edge : edge&.thaum_edge_leaf(direction:, order:)
      end

      # Recursively descend into this Octagram (or Layout root) to find its
      # first focusable leaf — used when Tab enters an Octagram unit.
      def thaum_first_focusable_leaf
        (thaum_subtree_children || []).each do |child|
          case child
          when Sigil
            return child if child.focusable?
          else
            leaf = child.thaum_first_focusable_leaf
            return leaf if leaf
          end
        end
        nil
      end

      # Mirror of thaum_first_focusable_leaf for Shift-Tab entry.
      def thaum_last_focusable_leaf
        (thaum_subtree_children || []).reverse_each do |child|
          case child
          when Sigil
            return child if child.focusable?
          else
            leaf = child.thaum_last_focusable_leaf
            return leaf if leaf
          end
        end
        nil
      end

      def thaum_focusable_descendant?
        !thaum_first_focusable_leaf.nil?
      end

      # True for a focus group that Tab treats as one stop: it has something
      # focusable and no focus group inside it does. A group holding other
      # groups is walked like a plain Octagram. Never true for the App (not
      # an Octagram) or an Overlay (an Octagram, but `focus_group` refuses
      # Overlay classes, so focus_group? is false): layer roots, not groups.
      def thaum_leaf_focus_group?
        return false unless is_a?(Octagram) && focus_group? && thaum_focusable_descendant?

        nested_octagrams.none? { |node| node.focus_group? && node.thaum_focusable_descendant? }
      end

      protected

      # thaum_focus_scope_units in declaration order.
      def declared_scope_units
        result = []
        (thaum_subtree_children || []).each do |child|
          case child
          when Sigil
            result << child if child.focusable?
          when Octagram
            result << child if child.thaum_focusable_descendant?
          end
        end
        result
      end

      private

      # A unit's place in `order`: a Sigil's own rank; an Octagram's, the
      # lowest rank among its leaves. nil when `order` has none of them.
      def unit_rank(unit, rank)
        return rank[unit] unless unit.is_a?(Octagram)

        (unit.thaum_subtree_leaves || []).filter_map { |leaf| rank[leaf] }.min
      end

      def validate_focus_order_node
        order = focus_order
        return if order.nil?

        unless order.is_a?(Array)
          raise FocusOrderError,
                "#{self.class}#focus_order must return an Array, got #{order.class}"
        end

        focusable = (thaum_subtree_leaves || []).select(&:focusable?)
        missing    = focusable - order
        extras     = order - focusable
        duplicates = order.tally.select { |_, c| c > 1 }.keys

        if missing.empty? && extras.empty? && duplicates.empty?
          validate_focus_order_runs(order)
          return
        end

        msg = "#{self.class}#focus_order is invalid:"
        msg += " missing #{missing.map(&:class).join(', ')};" unless missing.empty?
        msg += " unknown entries #{extras.map(&:class).join(', ')};" unless extras.empty?
        msg += " duplicates #{duplicates.map(&:class).join(', ')};" unless duplicates.empty?
        raise FocusOrderError, msg
      end

      # Tab moves one Octagram at a time (see Concerns::TabNavigation), so a
      # focus_order must list each nested Octagram's focusable Sigils, at any
      # depth, as one unbroken run, or Tab and focus_next would visit
      # different sequences (ADR 0002).
      def validate_focus_order_runs(order)
        position = {}.compare_by_identity
        order.each_with_index { |leaf, i| position[leaf] = i }
        nested_octagrams.each do |octagram|
          spots = (octagram.thaum_subtree_leaves || []).filter_map { |leaf| position[leaf] }
          next if spots.empty? || spots.max - spots.min + 1 == spots.size

          raise FocusOrderError,
                "#{self.class}#focus_order is invalid: it splits the Sigils of #{octagram.class}, " \
                "an Octagram inside it, into more than one run; list them together"
        end
      end

      # Every Octagram strictly inside this subtree, at any depth.
      def nested_octagrams
        Tree.nodes(self).select { |node| node.is_a?(Octagram) && !node.equal?(self) }
      end
    end
  end
end
