# frozen_string_literal: true

module Thaum
  class TextArea
    # Cursor movement for the movement keys: by cluster, by word (Ctrl or
    # Alt with Left/Right, or Alt-B/Alt-F), by visual row, Home/End and the
    # ends of the text.
    # None of it touches the text, the selection or the view; Selection#move
    # (which Alt-B/Alt-F go through) and render handle those.
    #
    # Reads TextArea's @lines, @row, @col, @goal, @page and its visual-row
    # mapping.
    module Motion
      EMOJI = /\p{Extended_Pictographic}|[\u{FE0F}\u{20E3}]/

      # Readline's word back/forward, which macOS terminals without "Option
      # as Meta" send for Option-Left/Right, as the arrow they stand for.
      # Only lowercase: the parser reports Alt-Shift-B as "B" with no shift
      # flag, and readline has no selecting word motion for a terminal to map
      # Option-Shift-arrow to, so an uppercase one is an app shortcut.
      ALT_WORD_ARROWS = { "b" => :left, "f" => :right }.freeze

      private

      def move_cursor(event)
        case event.key
        when :left      then word_key?(event) ? move_word_left : move_left
        when :right     then word_key?(event) ? move_word_right : move_right
        when :up        then move_vertical(-1)
        when :down      then move_vertical(1)
        when :page_up   then move_vertical(-@page)
        when :page_down then move_vertical(@page)
        when :home      then event.ctrl? ? place(0, 0) : move_home
        when :end       then event.ctrl? ? place_at_end(@lines.length - 1) : move_end
        end
      end

      # An unmodified arrow that can't move the cursor: Up on the first
      # visual row, Down on the last, Left at the very start of the text,
      # Right at its very end. With a selection it is not an edge: the
      # arrow collapses the selection.
      def edge_arrow?(event)
        return false if event.ctrl? || event.alt? || event.shift? || selection

        case event.key
        when :up, :down then vertical_edge?(event.key)
        when :left      then @row.zero? && @col.zero?
        when :right     then at_text_end?
        else false
        end
      end

      def at_text_end? = @row == @lines.length - 1 && @col >= clusters(@row).length

      def vertical_edge?(key)
        index = visual_position(@row, @col).first
        key == :up ? index.zero? : index >= visual_rows.length - 1
      end

      def word_key?(event) = event.ctrl? || event.alt?

      # Alt-B/Alt-F with no other modifier, moved as the Alt-arrow they stand
      # for, so a selection and the view behave as for Ctrl/Alt-Left/Right.
      # nil for any other key.
      def move_by_word(event)
        arrow = ALT_WORD_ARROWS[event.key] if event.alt? && !event.ctrl? && !event.shift?
        move(event.with(key: arrow)) if arrow
      end

      # A word is a run of letters, digits, underscores and marks; everything
      # else (spaces, punctuation, emoji, line breaks) is between words. An
      # emoji can start with a word character (keycap 1️⃣, ℹ️), so a cluster
      # with a pictograph, emoji presentation or a keycap (EMOJI) is not one.
      def word_char?(cluster) = cluster.match?(/\A[[:word:]]/) && !cluster.match?(EMOJI)

      # Back over what lies between words, across line starts, then to the
      # start of the word before it.
      def move_word_left
        row, col = cursor
        parts = clusters(row)
        loop do
          if col.positive? && !word_char?(parts[col - 1]) then col -= 1
          elsif col.zero? && row.positive?
            row -= 1
            parts = clusters(row)
            col = parts.length
          else
            break
          end
        end
        col -= 1 while col.positive? && word_char?(parts[col - 1])
        place(row, col)
      end

      # Forward over what lies between words, across line ends, then to the
      # end of the word after it.
      def move_word_right
        row, col = cursor
        parts = clusters(row)
        loop do
          if col < parts.length && !word_char?(parts[col]) then col += 1
          elsif col == parts.length && row < @lines.length - 1
            row += 1
            parts = clusters(row)
            col = 0
          else
            break
          end
        end
        col += 1 while col < parts.length && word_char?(parts[col])
        place(row, col)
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
