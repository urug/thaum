# frozen_string_literal: true

module Thaum
  class TextArea
    # Copied or cut text. A terminal app can't reach the system clipboard
    # itself, so the app decides what a copy means.
    CopiedEvent = Thaum::Event.define(:text)

    DEFAULT_COPY_KEYS = [
      KeyEvent.new(key: :insert, ctrl: true),
      KeyEvent.new(key: "c", alt: true)
    ].freeze

    DEFAULT_CUT_KEYS = [
      KeyEvent.new(key: :delete, shift: true),
      KeyEvent.new(key: "x", ctrl: true)
    ].freeze

    # The selected span of a TextArea: from @anchor, where it was started,
    # to the cursor. Shift with a movement key, or a mouse drag, extends it;
    # an unshifted move drops it; an edit replaces it.
    #
    # Reads TextArea's @lines, cursor and visual-row mapping; every edit
    # (splice, join_next_line, value=) clears @anchor.
    module Selection
      # The selected span as an exclusive Range of [line, cluster] positions,
      # start first whichever way it was made, or nil when nothing is selected.
      def selection
        return if @anchor.nil? || @anchor == cursor

        first, last = [@anchor, cursor].minmax
        first...last
      end

      def selected_text
        range = selection or return ""
        (r1, c1), (r2, c2) = range.begin, range.end
        return clusters(r1)[c1...c2].join if r1 == r2

        [clusters(r1)[c1..].join, *@lines[(r1 + 1)...r2], clusters(r2)[0...c2].join].join("\n")
      end

      private

      # Shift keeps (or starts) the selection. Without it the selection goes,
      # and Left/Right land on its near/far edge instead of moving.
      def move(event)
        if event.shift?
          @anchor ||= cursor
        elsif (range = selection) && %i[left right].include?(event.key)
          @anchor = nil
          place(*(event.key == :left ? range.begin : range.end))
          @follow = true
          return true
        else
          @anchor = nil
        end
        move_cursor(event)
        @follow = true
        true
      end

      # A plain press starts a new selection at the cursor's new place; a
      # drag or Shift-press extends the current one to it.
      def mouse_select(row, col, extend:)
        anchor = extend ? (@anchor || cursor) : nil
        place(row, col)
        @anchor = anchor || cursor
      end

      # A copy or cut key emits the selected text; a cut also deletes it.
      # Returns false, so the key acts as usual, when nothing is selected.
      def copy_or_cut(event)
        return false unless selection

        key = event.to_h.slice(*SUBMIT_MATCH)
        cut = @cut_keys.include?(key)
        return false unless cut || @copy_keys.include?(key)

        emit(CopiedEvent.new(text: selected_text))
        delete_selection if cut
        true
      end

      # Removes the selected text, cursor at where it began. Returns nil when
      # nothing is selected.
      def delete_selection
        range = selection or return
        (r1, c1), (r2, c2) = range.begin, range.end
        head = clusters(r1)[0...c1].join
        @lines[r1..r2] = [head + clusters(r2)[c2..].join]
        lines_changed
        place(r1, cluster_index_at(r1, head.length))
        @anchor = nil
        @follow = true
        true
      end

      # Redraws the selected part of each visible row in selection colors,
      # with one extra cell past the end of a line whose break is selected.
      # Highlighted, so it stays visible at 16 colors and with no color.
      def draw_selection(canvas, theme)
        range = selection or return
        top   = top_row
        style = { fg: theme.selection_fg, bg: theme.selection, highlight: true }
        canvas.height.times do |y|
          index = top + y
          row   = visual_rows[index] or break
          next unless row.line.between?(range.begin[0], range.end[0])

          draw_selected_row(canvas, index, y, range, style)
        end
      end

      # The selected clusters of +row+, sliced as draw_rows slices the row,
      # by shifting +left+ to where they start within it.
      def draw_selected_row(canvas, index, y, range, style)
        row = visual_rows[index]
        (r1, c1), (r2, c2) = range.begin, range.end
        start = row.line == r1 ? c1.clamp(row.start, row.stop) : row.start
        stop  = row.line == r2 ? c2.clamp(row.start, row.stop) : row.stop
        parts = clusters(row.line)
        from  = Thaum.display_width(parts[row.start...start].join)
        to    = Thaum.display_width(parts[row.start...stop].join)
        x, text = visual_rows.slice(row.with(start: start, stop: stop), left: @left - from, width: canvas.width)
        canvas.text(content: text, x: x, y: y, **style) unless text.empty?
        return unless row.line < r2 && visual_rows.last_row_of_line?(index)

        canvas.fill(x: to - @left, y: y, width: 1, height: 1, **style)
      end
    end
  end
end
