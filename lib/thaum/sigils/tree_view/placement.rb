# frozen_string_literal: true

module Thaum
  class TreeView
    # Where the cursor is: the Node input last put it on, and how it got
    # there. Readers and render work out where that Node is in the rows as
    # they are now (TreeView#current) and never store the answer, so a frame
    # or a read can't change what the cursor is.
    module Placement
      private

      # Fix the cursor where it is shown, so a Node removed in place and acted
      # on can't take it back when it returns. Called on input and on the
      # public calls that change the tree, never from render: a frame is not
      # input, so it mustn't decide where the cursor ends up.
      def settle = place(current)

      # Puts the cursor on node, a Node of rows; its path there is worked out
      # only if a later build no longer has it.
      def place(node, rows = row_cache)
        @current     = node
        @placed_in   = rows
        @placed_path = nil
      end

      def place_on_path(path)
        @current     = path.last
        @placed_in   = nil
        @placed_path = path
      end

      # Moves the cursor up to ancestor if it is below it.
      def place_on(ancestor)
        path = path_of(@current).to_a
        at   = path.index { |n| n.equal?(ancestor) } or return
        place_on_path(path[0..at])
      end

      # The Nodes from a root down to the cursor's Node where input last put
      # it, for falling back to its nearest ancestor. A memo: it depends only
      # on where the cursor was placed, never on when it is read.
      def placed_path = @placed_path ||= @placed_in&.path_to(@current)
    end
  end
end
