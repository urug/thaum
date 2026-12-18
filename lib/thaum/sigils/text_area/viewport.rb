# frozen_string_literal: true

module Thaum
  class TextArea
    # Which part of the text is on screen: @top (first visible line) and
    # @left (first visible display column). Render follows the cursor
    # (+scroll_into_view+) until the wheel scrolls (+scroll_lines+); the
    # next key that moves or edits the cursor sets @follow and render
    # follows it again. Vertical scrolling is counted in lines; soft wrap
    # changes what a line is in +scroll_lines+, +last_top+ and
    # +scroll_into_view+.
    #
    # Reads TextArea's @lines, @row, @page and +cursor_column+.
    module Viewport
      private

      # Inside the view only: the wheel can scroll the cursor out of it.
      def draw_cursor(canvas)
        x = cursor_column - @left
        y = @row - @top
        canvas.cursor(x: x, y: y) if x.between?(0, canvas.width - 1) && y.between?(0, canvas.height - 1)
      end

      # Follows the cursor unless the wheel has taken over; then only keeps
      # @top in range, since the height may have changed since the wheel.
      def place_view(width, height)
        return scroll_into_view(width, height) if @follow

        @top = @top.clamp(0, last_top)
      end

      # Scrolls +delta+ lines and stops following the cursor, so render keeps
      # the view where the wheel put it. Stops at the first line and the last
      # page, using the height from the last render.
      def scroll_lines(delta)
        @follow = false
        @top = (@top + delta).clamp(0, last_top)
      end

      # The top line that puts the last line at the bottom of the view.
      def last_top = [@lines.length - @page, 0].max

      # Moves the window the least distance that puts the cursor inside it.
      # The cursor may sit one column past the last character, so it needs
      # a column of its own at the right edge.
      def scroll_into_view(width, height)
        @top  = @row if @row < @top
        @top  = @row - height + 1 if @row >= @top + height
        col   = cursor_column
        @left = col if col < @left
        @left = col - width + 1 if col >= @left + width
        @top  = @top.clamp(0, [@lines.length - 1, 0].max)
        @left = [@left, 0].max
      end

      # The part of +line+ inside columns @left...@left + width, and the x to
      # draw it at. A wide character straddling the left edge is dropped and
      # the rest keeps its true column, so it lines up with the cursor.
      def visible_slice(line, width)
        col = 0
        x   = nil
        out = +""
        line.each_grapheme_cluster do |c|
          w = Thaum.display_width(c)
          if col >= @left
            break if col + w > @left + width

            x ||= col - @left
            out << c
          end
          col += w
        end
        [x || 0, out]
      end
    end
  end
end
