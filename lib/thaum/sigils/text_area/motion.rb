# frozen_string_literal: true

module Thaum
  class TextArea
    # Cursor movement for the movement keys: by cluster, by visual row,
    # Home/End and the ends of the text. None of it touches the text, the
    # selection or the view; Selection#move and render handle those.
    #
    # Reads TextArea's @lines, @row, @col, @goal, @page and its visual-row
    # mapping.
    module Motion
      private

      def move_cursor(event)
        case event.key
        when :left      then move_left
        when :right     then move_right
        when :up        then move_vertical(-1)
        when :down      then move_vertical(1)
        when :page_up   then move_vertical(-@page)
        when :page_down then move_vertical(@page)
        when :home      then event.ctrl? ? place(0, 0) : move_home
        when :end       then event.ctrl? ? place_at_end(@lines.length - 1) : move_end
        end
      end

      def place(row, col)
        @row  = row
        @col  = col
        @goal = nil
      end

      def place_at_end(row) = place(row, clusters(row).length)

      def move_left
        if @col.positive? then place(@row, @col - 1)
        elsif @row.positive? then place_at_end(@row - 1)
        end
      end

      def move_right
        if @col < clusters(@row).length then place(@row, @col + 1)
        elsif @row < @lines.length - 1 then place(@row + 1, 0)
        end
      end

      # Moves +delta+ visual rows, keeping the display column (within the row)
      # the cursor had before the first vertical move, so it survives passing
      # through short rows. Past the first row the cursor goes to the start of
      # the text; past the last, its end.
      def move_vertical(delta)
        index, x = visual_position(@row, @col)
        target = index + delta
        return place(0, 0) if target.negative?
        return place_at_end(@lines.length - 1) if target >= visual_rows.length

        @goal ||= x
        @row, @col = logical_position(target, @goal)
      end

      # Home and End act on the visual row, which is what the user sees as the
      # line; pressed again at that edge they go to the logical line's edge.
      # With wrap: :none the two are the same.
      def move_home
        row = visual_rows[visual_position(@row, @col).first]
        place(@row, @col == row.start ? 0 : row.start)
      end

      # The end of a row that is not its line's last is the next row's start,
      # so End stops before the row's last cluster to stay on this row.
      def move_end
        index = visual_position(@row, @col).first
        row   = visual_rows[index]
        edge  = visual_rows.last_row_of_line?(index) ? row.stop : row.stop - 1
        @col == edge ? place_at_end(@row) : place(@row, edge)
      end
    end
  end
end
