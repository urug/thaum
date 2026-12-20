# frozen_string_literal: true

module Thaum
  module Runtime
    # Mouse hit testing for a root's tree (the App's, or an overlay's).
    module HitTest
      module_function

      # Walk every leaf Sigil with an allocated rect, return the LAST one
      # whose rect contains (abs_x, abs_y). Tree.draw_walk is the order
      # Painter draws in, so on overlap the Sigil drawn on top wins.
      def hit(app:, abs_x:, abs_y:)
        hit = nil
        Tree.draw_walk(app) do |node|
          next unless node.is_a?(Sigil)

          rect = node.rect or next
          next unless point_in_rect?(x: abs_x, y: abs_y, rect: rect)

          hit = node
        end
        hit
      end

      def point_in_rect?(x:, y:, rect:)
        x >= rect.x && x < rect.x + rect.width && y >= rect.y && y < rect.y + rect.height
      end
    end
  end
end
