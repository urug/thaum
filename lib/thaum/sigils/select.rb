# frozen_string_literal: true

module Thaum
  class Select
    include Sigil

    SelectedEvent = Thaum::Event.define(:index, :item)

    attr_reader :items

    # An out-of-range cursor is clamped to the items, as in Tabs.
    # filter: true lets the user type to narrow the items (see Filter).
    def initialize(items:, cursor: 0, filter: false)
      @items  = items
      @filter = Filter.new if filter
      @cursor = cursor
      @cursor = self.cursor
    end

    # What the user typed to filter by ("" before they type), or nil when
    # the Select was built without filter: true.
    def query = @filter&.query

    # Replace the items, keeping the cursor on the same index or on the last
    # item if the list got shorter.
    def items=(new_items)
      @cursor = cursor # settle against the old items first
      @items  = new_items
      @cursor = cursor
      request_redraw
    end

    # Always within the items (0 when empty), even after the caller changed
    # the items array in place. While a filter query is typed it is still an
    # index into items, on one of the matches when there are any.
    def cursor
      index = @cursor.clamp(0, [items.length - 1, 0].max)
      @filter ? @filter.settle(index, items) : index
    end

    # The item under the cursor; nil when there are no items, or when a
    # filter query matches none of them.
    def current = (items[cursor] unless no_matches?)

    # Any key or paste settles an in-place shrink first, so the item the
    # user acted on stays put if the items grow back. A frame doesn't: until
    # input or items=, regrown items bring the cursor back where it was.
    def on_key(event)
      @cursor = cursor
      return query_changed if @filter&.on_key(event)

      case event.key
      when :down  then step(event, 1)
      when :up    then step(event, -1)
      when :enter then emit_selected
      else emit(event)
      end
    end

    # With filter: true, pasted text is typed into the query; without it,
    # a paste bubbles as from any Sigil.
    def on_paste(event)
      @cursor = cursor
      return super unless @filter

      query_changed if @filter.paste(event.text)
    end

    def render(canvas:, theme:)
      return draw(canvas: canvas, theme: theme) unless @filter

      @filter.holding { draw(canvas: canvas, theme: theme) }
    end

    private

    def draw(canvas:, theme:)
      at      = cursor
      canvas  = draw_query(canvas: canvas, theme: theme)
      offset  = scroll_offset(canvas.height)
      visible_range = offset...(offset + canvas.height)

      visible_range.each_with_index do |row_no, row_idx|
        item_idx = item_index(row_no) or next
        item = items[item_idx] or next
        row  = canvas.row(row_idx) or break

        selected = item_idx == at
        bg = selected ? theme.selection : theme.bg
        fg = selected ? theme.selection_fg : theme.fg
        row.fill(fg: fg, bg: bg, highlight: selected)
        row.text(content: label(item: item, row_no: row_no, fg: fg, bg: bg, selected: selected, theme: theme),
                 fg: fg, bg: bg)
      end
      draw_no_matches(canvas: canvas, theme: theme)
    end

    # Moves the cursor delta rows through the rows shown. An unmodified
    # arrow that can't move (at either end, or with no rows) is passed on;
    # a modified one stops at the ends.
    def step(event, delta)
      count  = matches&.size || items.length
      row    = cursor_row + delta
      at_end = count.zero? || !row.between?(0, count - 1)
      return emit(event) if edge?(event, at_end)
      return if count.zero?

      @cursor = item_index(row.clamp(0, count - 1))
    end

    # An unmodified arrow with nowhere further to go is passed on.
    def edge?(event, at_edge) = at_edge && FocusMove.arrow?(event)

    # The cursor's row among the rows shown.
    def cursor_row
      at   = cursor
      rows = matches or return at

      rows.index { |r| r.index == at } || 0
    end

    # A new query puts the cursor on its best match; clearing the query
    # leaves it on the item it was on.
    def query_changed
      rows = matches or return

      @cursor = rows.first&.index || @cursor
    end

    # The index into items of the row_no-th row shown (nil past the end).
    def item_index(row_no)
      rows = matches or return row_no

      rows[row_no]&.index
    end

    # The filter's rows while a query is typed; nil otherwise, when every
    # item shows in order and there is nothing to match.
    def matches = (@filter.rows(items) if @filter&.active?)

    # The item's text, or with a filter query, styled runs that underline
    # the matched characters. Unselected rows draw them in match_fg; the
    # cursor row keeps selection_fg, as match_fg may not read on selection.
    # The underline is what still shows a match at 16 colors or none.
    def label(item:, row_no:, fg:, bg:, selected:, theme:)
      rows = matches or return item.to_s

      matched = rows[row_no].positions
      plain   = Rendering::Style.new(fg: fg, bg: bg, highlight: selected)
      hit     = plain.with(fg: selected ? fg : theme.match_fg, underline: true)
      text    = Rendering::Glyphs.utf8(item.to_s)
      text.each_grapheme_cluster.with_index
          .chunk_while { |(_, a), (_, b)| matched.include?(a) == matched.include?(b) }
          .map { |run| [run.map(&:first).join, matched.include?(run.first.last) ? hit : plain] }
    end

    def no_matches? = matches&.empty?

    # With filter: true, draws the query line on the first row and returns
    # the canvas below it; otherwise returns the canvas.
    def draw_query(canvas:, theme:)
      return canvas unless @filter

      line = canvas.row(0) or return canvas
      shown = query_tail(width: line.width - 1)
      line.fill(bg: theme.input_bg)
      line.text(content: shown, fg: theme.fg, bg: theme.input_bg)
      line.text(content: " type to filter", x: 1, fg: theme.dim, bg: theme.input_bg) unless @filter.active?
      cursor_x = Thaum.display_width(shown)
      line.cursor(x: cursor_x, y: 0) if focused? && cursor_x < line.width
      canvas.inset(top: 1)
    end

    # "/" and the query, or as much of the query's end as fits in width
    # columns, so the end being typed stays in view with room for the
    # cursor after it.
    def query_tail(width:)
      clusters = "/#{@filter.query}".each_grapheme_cluster.to_a
      start = clusters.size
      used  = 0
      while start.positive?
        used += Thaum.display_width(clusters[start - 1])
        break if used > width

        start -= 1
      end
      clusters[[start, clusters.size - 1].min..].join
    end

    def draw_no_matches(canvas:, theme:)
      return unless no_matches?

      canvas.text(content: "no matches", fg: theme.dim, bg: theme.bg)
    end

    def emit_selected
      return if items.empty? || no_matches?

      emit SelectedEvent.new(index: cursor, item: items[cursor])
    end

    def scroll_offset(height)
      row = cursor_row
      return 0 if row < height

      row - height + 1
    end
  end
end
