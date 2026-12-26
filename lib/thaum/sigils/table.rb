# frozen_string_literal: true

module Thaum
  # scrollbar: true draws a vertical Scrollbar beside the data rows, which
  # are one column narrower for it. Clicking or dragging it scrolls the rows
  # without moving the cursor; the next key brings the cursor back into view.
  class Table
    include Sigil

    SelectedEvent = Thaum::Event.define(:index, :row)

    PAGE_STEP = 10

    attr_reader :headers, :rows, :widths, :offset

    def initialize(headers:, rows:, widths: nil, scrollbar: false)
      @headers = headers
      @rows    = rows
      @widths  = widths
      @cursor  = 0
      @offset  = 0
      @follow  = true # false once the scrollbar scrolls, until the next key
      @bars    = Scrollbar.bars_for(scrollbar, owner: "Table", allowed: [:vertical])
    end

    # Replace the rows, keeping the cursor on the same index or on the last
    # row if there are fewer now.
    def rows=(new_rows)
      @cursor = cursor # settle against the old rows first
      @rows   = new_rows
      @cursor = cursor
      @offset = @offset.clamp(0, @cursor) if @follow # a bar scroll may sit past the cursor
      request_redraw
    end

    # Always within the rows (0 when empty), even after the caller changed
    # the rows array in place.
    def cursor = @cursor.clamp(0, [rows.length - 1, 0].max)

    # Any key settles an in-place shrink first, so the row the user acted on
    # stays put if the rows grow back. A frame doesn't: until a key or
    # rows=, regrown rows bring the cursor back where it was.
    def on_key(event)
      @cursor = cursor
      @follow_was = @follow
      @follow = true
      case event.key
      when :up        then edge?(event, cursor.zero?) ? pass_on(event) : @cursor = [cursor - 1, 0].max
      when :down      then edge?(event, cursor >= rows.length - 1) ? pass_on(event) : step_down
      when :home      then @cursor = 0
      when :end       then @cursor = rows.length - 1 if rows.any?
      when :page_up   then @cursor = [cursor - PAGE_STEP, 0].max
      when :page_down then @cursor = [cursor + PAGE_STEP, rows.length - 1].min if rows.any?
      when :enter     then emit_selected
      else                 emit event
      end
    end

    def on_mouse(event)
      return if @bars.any? { |_, bar| bar.on_mouse(event, extent: extent) { |at| scroll_to(at) } }

      emit event
    end

    def reset_pointer_state = @bars.each_value(&:reset)

    def render(canvas:, theme:)
      canvas.fill(bg: theme.bg)
      body   = Scrollbar.content_canvas(canvas, @bars)
      widths = effective_widths(body.width)
      visible_offset(canvas)

      render_header(canvas: canvas, theme: theme, widths: widths)
      render_separator(canvas: canvas, theme: theme)
      render_data_rows(canvas: body, theme: theme, widths: widths)
      Scrollbar.render_bars(@bars, canvas: canvas, theme: theme, area: data_area(canvas)) { extent }
    end

    private

    # An unmodified arrow with nowhere further to go is passed on.
    def edge?(event, at_edge) = at_edge && FocusMove.arrow?(event)

    # Passes an edge arrow on, leaving the view where a bar scroll put it.
    def pass_on(event)
      @follow = @follow_was
      emit(event)
    end

    # One row down, stopping at the last (and not moving with no rows).
    def step_down = (@cursor = [cursor + 1, rows.length - 1].min if rows.any?)

    def data_area(canvas) = Rect.new(x: 0, y: 2, width: canvas.width, height: [canvas.height - 2, 0].max)

    def extent = Scrollbar::Extent.new(offset: @offset, content: rows.length, viewport: @data_height || 0)

    def scroll_to(offset)
      @follow = false
      @offset = offset
    end

    def emit_selected
      return if rows.empty?

      emit SelectedEvent.new(index: cursor, row: rows[cursor])
    end

    def render_header(canvas:, theme:, widths:)
      row = canvas.row(0) or return

      row.fill(bg: theme.bar_bg)
      row.text(content: format_cells(cells: @headers, widths: widths), fg: theme.accent, bg: theme.bar_bg)
    end

    def render_separator(canvas:, theme:)
      row = canvas.row(1) or return

      row.fill(bg: theme.bg)
      row.text(content: "─" * canvas.width, fg: theme.border, bg: theme.bg)
    end

    def render_data_rows(canvas:, theme:, widths:)
      visible_rows = canvas.height - 2
      return if visible_rows <= 0

      visible_rows.times do |i|
        file_idx = @offset + i
        row_data = rows[file_idx] or break
        row      = canvas.row(i + 2) or break

        selected = file_idx == cursor
        bg = selected ? theme.selection : theme.bg
        fg = selected ? theme.selection_fg : theme.fg
        row.fill(fg: fg, bg: bg, highlight: selected)
        row.text(content: format_cells(cells: row_data, widths: widths), fg: fg, bg: bg)
      end
    end

    def format_cells(cells:, widths:)
      cells.each_with_index.map { |cell, idx| fit(str: cell.to_s, width: widths[idx] || 0) }.join(" ")
    end

    # Pad with spaces or truncate to fit exactly `width` display columns.
    def fit(str:, width:)
      return "" if width <= 0

      w = Thaum.display_width(str)
      return str + (" " * (width - w)) if w <= width

      truncate_to_width(str: str, width: width)
    end

    def truncate_to_width(str:, width:)
      out = Rendering::Glyphs.slice(str, start_col: 0, max_cols: width)
      out + (" " * (width - Thaum.display_width(out)))
    end

    def visible_offset(canvas)
      visible_rows = @data_height = canvas.height - 2
      return @offset = 0 if visible_rows <= 0

      if @follow && cursor < @offset
        @offset = cursor
      elsif @follow && cursor >= @offset + visible_rows
        @offset = cursor - visible_rows + 1
      end

      max_offset = [rows.length - visible_rows, 0].max
      @offset = @offset.clamp(0, max_offset)
    end

    def effective_widths(canvas_width)
      return widths if widths

      col_count = headers.length
      return [] if col_count.zero?

      max_widths = column_max_widths(col_count)
      separators = col_count - 1
      total_max  = max_widths.sum
      budget     = canvas_width - separators

      return max_widths if total_max <= budget || budget <= 0

      scale_widths(max_widths: max_widths, total_max: total_max, budget: budget)
    end

    def column_max_widths(col_count)
      Array.new(col_count) do |idx|
        header_w = Thaum.display_width((headers[idx] || "").to_s)
        row_w    = rows.map { |r| Thaum.display_width((r[idx] || "").to_s) }.max || 0
        [header_w, row_w].max
      end
    end

    def scale_widths(max_widths:, total_max:, budget:)
      scaled = max_widths.map { |w| (budget * w / total_max).floor }
      leftover = budget - scaled.sum
      scaled[-1] += leftover if scaled.any?
      scaled
    end
  end
end
