# frozen_string_literal: true

module Thaum
  class TextArea
    # Which part of the text is on screen, counted in visual rows (see
    # VisualRows). @top and @top_sub anchor the first visible row to a
    # logical line and a row within it, so an edit above the view or a
    # rewrap on resize keeps the same text at the top. @left is the first
    # visible display column, always 0 when wrapping. Render follows the
    # cursor (+scroll_into_view+) until the wheel scrolls (+scroll_rows+);
    # the next key that moves or edits the cursor sets @follow and render
    # follows it again.
    #
    # Reads TextArea's @lines, @row, @col, @page and its visual-row mapping.
    module Viewport
      private

      # Index into visual_rows of the first visible row.
      def top_row
        rows = visual_rows.rows_of(@top.clamp(0, @lines.length - 1))
        (rows.first + @top_sub).clamp(rows.first, rows.last)
      end

      def top_row=(index)
        @top     = visual_rows[index].line
        @top_sub = index - visual_rows.rows_of(@top).first
      end

      def draw_rows(canvas, theme)
        top = top_row
        canvas.height.times do |y|
          row = visual_rows[top + y] or break
          x, visible = visual_rows.slice(row, left: @left, width: canvas.width)
          canvas.text(content: visible, x: x, y: y, fg: theme.fg, bg: theme.input_bg)
        end
      end

      # Inside the view only: the wheel can scroll the cursor out of it.
      # Whitespace hanging past the edge of a word-wrapped row would put the
      # cursor past the last column; it is drawn in the last column instead.
      def draw_cursor(canvas)
        index, x = visual_position(@row, @col)
        x = [x, canvas.width - 1].min if wrapping?
        x -= @left
        y = index - top_row
        canvas.cursor(x: x, y: y) if x.between?(0, canvas.width - 1) && y.between?(0, canvas.height - 1)
      end

      # Follows the cursor unless the wheel has taken over; then only keeps
      # the top in range, since the height or width may have changed since.
      # A wrapped view never scrolls sideways, even if wrap was turned on
      # while the wheel had stopped it following.
      def place_view(width, height)
        return scroll_into_view(width, height) if @follow

        @left = 0 if wrapping?
        self.top_row = top_row.clamp(0, last_top)
      end

      # Scrolls +delta+ visual rows and stops following the cursor, so render
      # keeps the view where the wheel put it. Stops at the first row and the
      # last page, using the height and width from the last render.
      def scroll_rows(delta)
        @follow = false
        self.top_row = (top_row + delta).clamp(0, last_top)
      end

      # The top row that puts the last row at the bottom of the view.
      def last_top = [visual_rows.length - @page, 0].max

      # Moves the window the least distance that puts the cursor inside it.
      # Without wrapping, the cursor may sit one column past the last
      # character, so it needs a column of its own at the right edge.
      def scroll_into_view(width, height)
        index, x = visual_position(@row, @col)
        top = top_row
        top = index if index < top
        top = index - height + 1 if index >= top + height
        self.top_row = top.clamp(0, visual_rows.length - 1)
        return @left = 0 if wrapping?

        @left = x if x < @left
        @left = x - width + 1 if x >= @left + width
        @left = [@left, 0].max
      end
    end
  end
end
