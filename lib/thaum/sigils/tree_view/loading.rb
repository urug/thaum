# frozen_string_literal: true

module Thaum
  class TreeView
    # Loading a node's children through children_for, now or later. A loader
    # that returns PENDING leaves the node loading until loaded or load_failed.
    # Both are called on the main loop (see TreeView); nothing here is
    # thread-safe.
    module Loading
      # Returned by children_for when the children will arrive later, through
      # loaded or load_failed.
      PENDING = Object.new.tap { |o| o.define_singleton_method(:inspect) { "Thaum::TreeView::PENDING" } }.freeze

      LOADING_LABEL = "… loading"

      # Whether children_for returned PENDING for node and no result came yet.
      def loading?(node) = loading_nodes.include?(node)

      # The children of a loading node have arrived. Returns false, and
      # changes nothing, when node isn't loading or has left the tree.
      def loaded(node, kids)
        return false unless finish_loading(node)

        node.children = kids.to_a
        @expanded.delete(node) if node.children.empty?
        invalidate_rows
        true
      end

      # Loading node failed: it collapses and stays unloaded, so the next
      # expand calls children_for again. Returns false when node isn't
      # loading or has left the tree.
      def load_failed(node)
        return false unless finish_loading(node)

        @expanded.delete(node)
        invalidate_rows
        true
      end

      private

      def loading_nodes = @loading_nodes ||= Set.new.compare_by_identity

      # After roots=: a load for a node that left the tree can't land.
      # finish_loading checks this too; pruning keeps the set from growing.
      def forget_detached_loads
        @loading_nodes = Set.new.compare_by_identity.merge(loading_nodes.select { |n| path_of(n) })
      end

      # Ends node's load; true when the result should be applied. A node no
      # longer in the tree (its roots were replaced, say) is detached, and
      # its late result is dropped rather than written into it.
      def finish_loading(node)
        loading_nodes.delete?(node) && !path_of(node).nil?
      end

      # :loaded, :pending (children_for returned PENDING, now or earlier) or
      # :failed.
      def load(node)
        return :loaded if node.children
        return :pending if loading?(node)

        kids = Thaum.safe_invoke("#{self.class}#children_for") do
          @children_for.call(node) or raise TypeError, "children_for returned nil"
        end
        return :failed if kids.nil?
        return start_loading(node) if kids.equal?(PENDING)

        node.children = kids.to_a
        :loaded
      end

      def start_loading(node)
        loading_nodes << node
        :pending
      end

      # The row under an expanded node that is loading.
      def draw_placeholder(line:, row:, theme:)
        guides = row.guides.map { |open| open ? "│ " : "  " }.join
        line.text(content: "#{guides}└── #{LOADING_LABEL}", fg: theme.dim, bg: theme.bg)
      end
    end
  end
end
