# frozen_string_literal: true

module Thaum
  class TextArea
    # The edits themselves: inserting text, deleting a cluster either side
    # of the cursor, and joining lines. Every change to the text but
    # +value=+ goes through replace_span, which records it for undo as an
    # edit of the +kind+ its caller names (see History).
    #
    # Reads and writes TextArea's @lines, @row, @col, @goal and @anchor.
    module Editing
      private

      # Rebuilds the current line from the clusters before +before+, +text+
      # (which may contain line breaks), and the clusters from +cut+ on. The
      # cursor ends just after +text+; if text fuses with its neighbour into
      # one cluster, the cursor moves to the end of that cluster.
      def splice(text, before:, cut:, kind:)
        parts = clusters(@row)
        replace_span(@row..@row, parts[0...before].join, text, parts[cut..].join, kind:)
      end

      # Replaces lines +rows+ with +head+ + +text+ + +tail+, built as strings
      # in one step so the cursor lands just after +text+ even when head and
      # tail would fuse into one cluster without it.
      def replace_span(rows, head, text, tail, kind:)
        first, *rest = (head + text).split("\n", -1)
        new_lines = [first || +"", *rest]
        last = new_lines.pop
        undoable(rows, [*new_lines, last + tail], kind) do
          @row  = rows.begin + new_lines.length
          @col  = cluster_index_at(@row, last.length)
          @goal = nil
          @anchor = nil
        end
        lines_changed
      end

      # Number of clusters on +row+ that start before codepoint offset +pos+.
      def cluster_index_at(row, pos)
        start = 0
        clusters(row).count do |c|
          starts_before = start < pos
          start += c.length
          starts_before
        end
      end

      # +kind+ is :type for a typed character, :newline for Enter and
      # :paste for a paste. Over a selection, any of them replaces it.
      def insert(text, kind)
        @follow = true
        replace_selection(text) || splice(text, before: @col, cut: @col, kind:)
      end

      def backspace
        if @col.positive?
          splice("", before: @col - 1, cut: @col, kind: :backspace)
        elsif @row.positive?
          join_lines(@row - 1, kind: :backspace)
        end
      end

      def delete_forward
        if @col < clusters(@row).length
          splice("", before: @col, cut: @col + 1, kind: :delete)
        elsif @row < @lines.length - 1
          join_lines(@row, kind: :delete)
        end
      end

      # Appends line +row+ + 1 to line +row+, cursor at the seam.
      def join_lines(row, kind:) = replace_span(row..(row + 1), @lines[row], "", @lines[row + 1], kind:)
    end
  end
end
