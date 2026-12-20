# frozen_string_literal: true

module Thaum
  class TextArea
    # Copied or cut text. TextArea doesn't touch the clipboard itself, so
    # the app decides what a copy means; App#copy_to_clipboard sends it to
    # the system clipboard.
    CopiedEvent = Thaum::Event.define(:text)

    DEFAULT_COPY_KEYS = [
      KeyEvent.new(key: :insert, ctrl: true),
      KeyEvent.new(key: "c", alt: true)
    ].freeze

    DEFAULT_CUT_KEYS = [
      KeyEvent.new(key: :delete, shift: true),
      KeyEvent.new(key: "x", ctrl: true)
    ].freeze

    DEFAULT_SELECT_ALL_KEYS = [KeyEvent.new(key: "a", ctrl: true)].freeze

    # Seconds between two presses on the same cluster for a double-click.
    DOUBLE_CLICK_TIME = 0.5

    DEFAULT_CLOCK = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }

    # The selected span of a TextArea: from @anchor, where it was started,
    # to the cursor. Shift with a movement key, or a mouse drag, extends it;
    # an unshifted move drops it; an edit replaces it. A select-all key
    # selects the whole text, and a double-click the word under the pointer.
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

      # Leaving the tree forgets the last press, so a click after a remount
      # is never the second half of a double-click.
      def reset_pointer_state = forget_click

      def selected_text
        range = selection or return ""
        (r1, c1), (r2, c2) = range.begin, range.end
        return clusters(r1)[c1...c2].join if r1 == r2

        [clusters(r1)[c1..].join, *@lines[(r1 + 1)...r2], clusters(r2)[0...c2].join].join("\n")
      end

      private

      # Shift keeps (or starts) the selection. Without it the selection goes,
      # and Left/Right land on its near/far edge instead of moving. Any move
      # ends a run of typing for undo.
      def move(event)
        @history.seal
        if event.shift?
          @anchor ||= cursor
        elsif (range = selection) && %i[left right].include?(event.key) && !word_key?(event)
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

      # Selects the whole text, the cursor at its end.
      def select_all
        @history.seal
        place_at_end(@lines.length - 1)
        @anchor = [0, 0]
        @follow = true
      end

      def select_all_key?(event) = @select_all_keys.include?(event.to_h.slice(*SUBMIT_MATCH))

      # A plain press starts a new selection at the cursor's new place, or,
      # as the second press of a double-click, selects the word there; a
      # drag or Shift-press extends the current one to it.
      def mouse_select(row, col, extend:)
        @history.seal
        return select_word_at(row, col) if !extend && double_click?(row, col)

        anchor = extend ? (@anchor || cursor) : nil
        place(row, col)
        @anchor = anchor || cursor
      end

      # Records a plain press at (row, col) and says whether it is the second
      # of a double-click: the same cluster, within DOUBLE_CLICK_TIME of the
      # last plain press. A double-click is forgotten, so a third press
      # starts over.
      def double_click?(row, col)
        now = @clock.call
        last = @last_click
        @last_click = [row, col, now]
        return false unless last && last[0, 2] == [row, col] && now - last[2] <= DOUBLE_CLICK_TIME

        @last_click = nil
        true
      end

      def forget_click = @last_click = nil

      # Selects the run of clusters of the same kind (word, space or other)
      # around (row, col), the cursor at its end. Past the end of a line it
      # takes the line's last cluster; an empty line selects nothing.
      def select_word_at(row, col)
        parts = clusters(row)
        if parts.empty?
          place(row, 0)
          return @anchor = cursor
        end

        probe = [col, parts.length - 1].min
        kind  = cluster_kind(parts[probe])
        first = probe
        first -= 1 while first.positive? && cluster_kind(parts[first - 1]) == kind
        last = probe + 1
        last += 1 while last < parts.length && cluster_kind(parts[last]) == kind
        place(row, last)
        @anchor = [row, first]
      end

      def cluster_kind(cluster)
        if word_char?(cluster) then :word
        elsif cluster.match?(/\A[[:space:]]/) then :space
        else :other
        end
      end

      # A copy or cut key emits the selected text; a cut also deletes it.
      # Returns false, so the key acts as usual, when nothing is selected.
      def copy_or_cut(event)
        return false unless selection

        key = event.to_h.slice(*SUBMIT_MATCH)
        cut = @cut_keys.include?(key)
        return false unless cut || @copy_keys.include?(key)

        emit(CopiedEvent.new(text: selected_text))
        replace_selection if cut
        true
      end

      # Replaces the selected text with +text+ (by default, deletes it), the
      # cursor just after it. Returns nil when nothing is selected.
      def replace_selection(text = "")
        range = selection or return
        (r1, c1), (r2, c2) = range.begin, range.end
        replace_span(r1..r2, clusters(r1)[0...c1].join, text, clusters(r2)[c2..].join, kind: :replace)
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
