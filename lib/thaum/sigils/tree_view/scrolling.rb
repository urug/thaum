# frozen_string_literal: true

module Thaum
  class TreeView
    # Which rows are on screen. @offset is the first visible row and @height
    # the viewport's, from the last render. Render follows the cursor
    # (+scroll_into_view+) until the wheel or the scrollbar scrolls
    # (+scroll_by+); the next key sets @follow and render follows it again.
    #
    # Reads TreeView's visible rows, cursor and @bars.
    module Scrolling
      def reset_pointer_state = @bars.each_value(&:reset)

      private

      def extent = Scrollbar::Extent.new(offset: @offset, content: visible_rows.length, viewport: @height)

      def scroll_by(delta)
        @follow = false
        max     = [visible_rows.length - @height, 0].max
        @offset = (@offset + delta).clamp(0, max)
      end

      def scroll_into_view(rows)
        height = @height
        return @offset = 0 if height <= 0

        if @follow
          idx = cursor
          @offset = idx if idx < @offset
          @offset = idx - height + 1 if idx >= @offset + height
        end
        @offset = @offset.clamp(0, [rows.length - height, 0].max)
      end
    end
  end
end
