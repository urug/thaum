# frozen_string_literal: true

module Thaum
  class TextArea
    # The wrap mode and the visual rows it produces. visual_rows,
    # visual_position and logical_position are the mapping between (line,
    # cluster) and (row index, display column); see VisualRows. The rows are
    # rebuilt lazily after any change to the text, the width or the mode.
    #
    # Reads TextArea's @lines; render sets the width.
    module Wrapping
      # :none, :char or :word; see the class comment.
      attr_reader :wrap

      # Changes the wrap mode; the text and cursor are kept.
      def wrap=(mode)
        unless WRAP_MODES.include?(mode)
          raise ArgumentError, "wrap must be one of #{WRAP_MODES.inspect}, got #{mode.inspect}"
        end

        @wrap = mode
        lines_changed
        request_redraw
      end

      private

      def visual_rows = @visual_rows ||= VisualRows.new(@lines, wrap: @wrap, width: @width)

      def visual_position(line, col) = visual_rows.visual_position(line, col)

      def logical_position(index, x) = visual_rows.logical_position(index, x)

      # The text, width or mode changed. A press before the change points at
      # other text, so it can't start a double-click either.
      def lines_changed
        @visual_rows = nil
        forget_click
      end

      def wrapping? = @wrap != :none

      def width=(width)
        return if @width == width

        @width = width
        lines_changed if wrapping?
      end
    end
  end
end
