# frozen_string_literal: true

module Thaum
  class TextArea
    # The edits themselves: inserting text, deleting a cluster either side
    # of the cursor, and joining lines. Every change to the text but
    # +value=+ goes through replace_span.
    #
    # Reads and writes TextArea's @lines, @row, @col, @goal and @anchor.
    module Editing
      private

      # Rebuilds the current line from the clusters before +before+, +text+
      # (which may contain line breaks), and the clusters from +cut+ on. The
      # cursor ends just after +text+; if text fuses with its neighbour into
      # one cluster, the cursor moves to the end of that cluster.
      def splice(text, before:, cut:)
        parts = clusters(@row)
        replace_span(@row..@row, parts[0...before].join, text, parts[cut..].join)
      end

      # Replaces lines +rows+ with +head+ + +text+ + +tail+, built as strings
      # in one step so the cursor lands just after +text+ even when head and
      # tail would fuse into one cluster without it.
      def replace_span(rows, head, text, tail)
        first, *rest = (head + text).split("\n", -1)
        new_lines = [first || +"", *rest]
        last = new_lines.pop
        @lines[rows] = [*new_lines, last + tail]
        @row  = rows.begin + new_lines.length
        @col  = cluster_index_at(@row, last.length)
        @goal = nil
        @anchor = nil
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

      def insert(text)
        @follow = true
        replace_selection(text) || splice(text, before: @col, cut: @col)
      end

      def backspace
        if @col.positive?
          splice("", before: @col - 1, cut: @col)
        elsif @row.positive?
          @row -= 1
          join_next_line
        end
      end

      def delete_forward
        if @col < clusters(@row).length
          splice("", before: @col, cut: @col + 1)
        elsif @row < @lines.length - 1
          join_next_line
        end
      end

      # Appends the next line to the cursor's line, cursor at the seam.
      def join_next_line
        seam = @lines[@row].length
        @lines[@row] = @lines[@row] + @lines.delete_at(@row + 1)
        @col  = cluster_index_at(@row, seam)
        @goal = nil
        @anchor = nil
        lines_changed
      end
    end
  end
end
