# frozen_string_literal: true

module Thaum
  module Concerns
    # Included by Layout (and so App and Octagram).
    # Read-only queries over a Layout's partition tree for focus: the Tab
    # order of a subtree, the units of a focus scope, the first and last
    # focusable leaf, and focus_order validation. Reads the tree through
    # Layout's readers (subtree_children, subtree_leaves, child_layouts).
    module FocusTree
      # Override on any Layout node (including App) to specify a Tab traversal
      # order for that subtree. Return an array of leaf Sigils. nil (default)
      # means "use left-to-right leaf order."
      def focus_order = nil

      # Walk this Layout node and every descendant Layout, raising
      # FocusOrderError if any defines a focus_order that does not exactly
      # cover the focusable leaves in its subtree.
      def validate_focus_order_tree
        validate_focus_order_node
        (child_layouts || []).each(&:validate_focus_order_tree)
      end

      # Build the Tab traversal order for this subtree, recursively expanding
      # any nested Layout that itself has focus_order. When no focus_order is
      # defined at any level, this falls through to left-to-right leaf order.
      def effective_focus_order
        order = focus_order
        return order if order

        result = []
        layout_subtree_in_order.each do |node|
          if node.is_a?(Sigil)
            result << node if node.focusable?
          else
            result.concat(node.effective_focus_order)
          end
        end
        result
      end

      # The direct children of this Layout in declaration order — both Sigils
      # and nested Layouts. Built during partition (see place_child).
      def layout_subtree_in_order = subtree_children || []

      # Scope units for Tab cycling within THIS focus scope. A "scope" is the
      # App or an Octagram. A unit is either a focusable Sigil (reached through
      # plain Layouts only) or a nested Octagram (which appears as one unit and
      # is itself a scope). Plain Layouts are transparent — their units are
      # flattened into the parent scope.
      #
      # Units are ordered by `order`, a list of leaf Sigils (by default this
      # subtree's effective_focus_order; App Tab passes the App's, so an
      # ancestor's focus_order counts too). Each unit takes the place of the
      # first leaf in `order` that it covers; units `order` doesn't cover
      # follow in declaration order. A focus_order that interleaves one
      # Octagram's leaves with others can't be kept at unit level: the
      # Octagram goes where its first leaf is.
      def focus_scope_units(order: effective_focus_order)
        units = declared_scope_units
        units.each_with_index.sort_by do |unit, i|
          [order.index { |leaf| unit.equal?(leaf) || octagram_covers?(unit, leaf) } || order.size, i]
        end.map(&:first)
      end

      # Recursively descend into this Octagram (or plain Layout) to find its
      # first focusable leaf — used when Tab enters an Octagram unit.
      def first_focusable_leaf
        (subtree_children || []).each do |child|
          case child
          when Sigil
            return child if child.focusable?
          else
            leaf = child.first_focusable_leaf if child.respond_to?(:first_focusable_leaf)
            return leaf if leaf
          end
        end
        nil
      end

      # Mirror of first_focusable_leaf for Shift-Tab entry.
      def last_focusable_leaf
        (subtree_children || []).reverse_each do |child|
          case child
          when Sigil
            return child if child.focusable?
          else
            leaf = child.last_focusable_leaf if child.respond_to?(:last_focusable_leaf)
            return leaf if leaf
          end
        end
        nil
      end

      def focusable_descendant?
        !first_focusable_leaf.nil?
      end

      protected

      # focus_scope_units in declaration order.
      def declared_scope_units
        result = []
        (subtree_children || []).each do |child|
          case child
          when Sigil
            result << child if child.focusable?
          when Octagram
            result << child if child.focusable_descendant?
          else
            result.concat(child.declared_scope_units) if child.respond_to?(:declared_scope_units, true)
          end
        end
        result
      end

      private

      def octagram_covers?(unit, leaf)
        unit.is_a?(Octagram) && (unit.subtree_leaves || []).any? { |l| l.equal?(leaf) }
      end

      def validate_focus_order_node
        order = focus_order
        return if order.nil?

        unless order.is_a?(Array)
          raise FocusOrderError,
                "#{self.class}#focus_order must return an Array, got #{order.class}"
        end

        focusable = (subtree_leaves || []).select(&:focusable?)
        missing    = focusable - order
        extras     = order - focusable
        duplicates = order.tally.select { |_, c| c > 1 }.keys

        return if missing.empty? && extras.empty? && duplicates.empty?

        msg = "#{self.class}#focus_order is invalid:"
        msg += " missing #{missing.map(&:class).join(', ')};" unless missing.empty?
        msg += " unknown entries #{extras.map(&:class).join(', ')};" unless extras.empty?
        msg += " duplicates #{duplicates.map(&:class).join(', ')};" unless duplicates.empty?
        raise FocusOrderError, msg
      end
    end
  end
end
