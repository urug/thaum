# frozen_string_literal: true

module Thaum
  # A scrollable viewport over a list of pre-rendered text rows.
  #
  # This is the row-list variant — apps supply an Array of String rows
  # (one row per element) and ScrollView handles vertical + horizontal
  # scrolling. Long rows are sliced by display columns, so wide chars
  # (CJK, emoji) scroll cleanly.
  #
  # scrollbar: draws a proportional Scrollbar inside the view: true or
  # :vertical in its last column, :horizontal in its last row, :both in
  # both. The content gets one column (row) less, and a vertical bar
  # replaces the ▲/▼ indicators. Clicking the track pages toward the click;
  # dragging the thumb scrolls. The default, false, draws no bar.
  class ScrollView
    include Sigil

    WHEEL_STEP = 3

    attr_reader :offset_y, :offset_x, :rows

    def initialize(rows: [], scrollbar: false)
      @rows     = rows
      @offset_y = 0
      @offset_x = 0
      @bars     = Scrollbar.bars_for(scrollbar, owner: "ScrollView")
    end

    def rows=(new_rows)
      @rows = new_rows
      @offset_y = @offset_y.clamp(0, [rows.length - 1, 0].max)
      @offset_y = 0 if rows.empty?
      @offset_x = @offset_x.clamp(0, max_x)
    end

    def on_key(event)
      case event.key
      when :up        then edge?(event, @offset_y.zero?) ? emit(event) : @offset_y = [@offset_y - 1, 0].max
      when :down      then edge?(event, @offset_y >= bottom_offset) ? emit(event) : step_down
      when :page_up   then @offset_y = [@offset_y - 10, 0].max
      when :page_down then @offset_y = [@offset_y + 10, max_offset_y_estimate].min
      when :home      then @offset_y = 0
      when :end       then @offset_y = max_offset_y_estimate
      when :left      then edge?(event, @offset_x.zero?) ? emit(event) : @offset_x = [@offset_x - 1, 0].max
      when :right     then edge?(event, @offset_x >= right_edge) ? emit(event) : @offset_x = [@offset_x + 1, max_x].min
      else                 emit event
      end
    end

    def on_mouse(event)
      return if @bars.any? { |axis, bar| bar.on_mouse(event, extent: extent(axis)) { |at| scroll_to(axis, at) } }

      case event.button
      when :wheel_up   then @offset_y = [@offset_y - WHEEL_STEP, 0].max
      when :wheel_down then @offset_y = [@offset_y + WHEEL_STEP, max_offset_y_estimate].min
      else                  emit event
      end
    end

    def reset_pointer_state = @bars.each_value(&:reset)

    def render(canvas:, theme:)
      canvas.fill(bg: theme.bg)
      render_rows(canvas: Scrollbar.content_canvas(canvas, @bars), theme: theme)
      Scrollbar.render_bars(@bars, canvas: canvas, theme: theme) { |axis| extent(axis) }
    end

    private

    # An unmodified arrow with nowhere further to scroll is passed on.
    def edge?(event, at_edge) = at_edge && FocusMove.arrow?(event)

    def step_down = @offset_y = [@offset_y + 1, max_offset_y_estimate].min

    # The offset of the last page once drawn (render clamps to it); before
    # the first render, the last row.
    def bottom_offset = @view_height ? [rows.length - @view_height, 0].max : max_offset_y_estimate

    # With a horizontal bar, render stops at the last full view, so that is
    # the right edge; without one, the last column.
    def right_edge
      return max_x unless @view_width && @bars.key?(:horizontal)

      [widest - @view_width, 0].max
    end

    def render_rows(canvas:, theme:)
      @view_width  = canvas.width
      @view_height = canvas.height

      # Per-canvas vertical clamp: don't scroll past the last page.
      max_offset = [rows.length - canvas.height, 0].max
      @offset_y = max_offset if @offset_y > max_offset
      # A horizontal bar's thumb ends at the last full view: stop there too.
      @offset_x = @offset_x.clamp(0, [widest - canvas.width, 0].max) if @bars.key?(:horizontal)

      canvas.height.times do |row_idx|
        file_row = @offset_y + row_idx
        text     = rows[file_row]
        break if text.nil?

        sliced = Rendering::Glyphs.slice(text, start_col: @offset_x, max_cols: canvas.width)
        canvas.row(row_idx).text(content: sliced, fg: theme.fg)
      end

      draw_indicators(canvas: canvas, theme: theme) unless @bars.key?(:vertical)
    end

    def widest = rows.map { |s| Thaum.display_width(s) }.max || 0

    # Where the view is on +axis+, by the size it was last drawn at.
    def extent(axis)
      if axis == :vertical
        Scrollbar::Extent.new(offset: @offset_y, content: rows.length, viewport: @view_height || 0)
      else
        Scrollbar::Extent.new(offset: @offset_x, content: widest, viewport: @view_width || 0)
      end
    end

    def scroll_to(axis, offset)
      axis == :vertical ? @offset_y = offset : @offset_x = offset
    end

    def max_offset_y_estimate
      [rows.length - 1, 0].max
    end

    def max_x = [widest - 1, 0].max

    def draw_indicators(canvas:, theme:)
      return if canvas.width.zero? || canvas.height.zero?

      canvas.text(content: "▲", x: canvas.width - 1, y: 0, fg: theme.dim) if @offset_y.positive?

      bottom_visible_row = @offset_y + canvas.height
      return unless bottom_visible_row < rows.length

      canvas.text(content: "▼", x: canvas.width - 1, y: canvas.height - 1, fg: theme.dim)
    end
  end
end
