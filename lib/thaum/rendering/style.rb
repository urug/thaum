# frozen_string_literal: true

module Thaum
  module Rendering
    # highlight marks state a widget shows through color (a selected row, an
    # active tab, focus). The renderer draws it as reverse video where colors
    # may not tell it apart (16 colors or none) and ignores it otherwise, so
    # give a highlighted cell both fg and bg.
    Style = Data.define(:fg, :bg, :bold, :italic, :underline, :dim, :highlight) do
      def initialize(fg: nil, bg: nil, bold: false, italic: false, underline: false, dim: false, highlight: false)
        super
      end

      def empty? = !fg && !bg && !bold && !italic && !underline && !dim && !highlight
    end
  end
end
