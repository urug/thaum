# frozen_string_literal: true

module Thaum
  # A 2D grid of Cells, addressed by (x:, y:) with (0, 0) at the top-left.
  module Rendering
    class Buffer
      attr_reader :width, :height
      attr_accessor :cursor

      def initialize(width:, height:)
        @width  = width
        @height = height
        @cursor = nil # [x, y] in buffer coords, or nil to hide
        # Stored row-major: @cells[y][x]. Public API takes (x:, y:) per convention,
        # but rows-of-columns makes row iteration and row_text natural.
        @cells = Array.new(height) { Array.new(width) { Cell.new } }
      end

      def cell(x:, y:)
        @cells[y][x]
      end

      def row_text(y:)
        @cells[y].map(&:char).join
      end

      # Writes one glyph (a grapheme cluster) at (x, y). A wide glyph also
      # claims x + 1, which holds a Glyphs::CONTINUATION cell; a wide glyph
      # with no room for its right half becomes " ".
      #
      # Overwriting either half of an existing wide glyph blanks the other
      # half to " ", keeping its style. Otherwise the terminal would draw a
      # 2-column glyph into a 1-column slot and shift the rest of the row.
      def set(x:, y:, char:, style: nil)
        return unless cover?(x:, y:)

        row  = @cells[y]
        wide = Glyphs.wide?(char)
        if wide && x + 1 >= @width
          char = " "
          wide = false
        end
        release_orphans(row: row, first: x, last: wide ? x + 1 : x)

        current = row[x]
        # When both the existing and incoming chars are box-drawing glyphs,
        # merge their segments so adjacent borders form correct junctions.
        # For any other pair, the new char wins (existing behavior).
        resolved = BoxDrawing.merge(existing: current.char, incoming: char)
        row[x] = current.with(char: resolved, style: style || current.style)
        row[x + 1] = row[x + 1].with(char: Glyphs::CONTINUATION, style: row[x].style) if wide
      end

      # Replaces the style of each cell in `rect` (buffer coordinates,
      # clipped to the buffer) with the block's answer for it, keeping its
      # character. A wide glyph's two cells always share a style, since the
      # terminal draws the glyph in its left cell's: restyling either half
      # restyles both, once.
      def restyle(rect)
        cols = [rect.x, 0].max...[rect.x + rect.width, @width].min
        rows = [rect.y, 0].max...[rect.y + rect.height, @height].min
        rows.each do |y|
          row = @cells[y]
          cols.each do |x|
            next if row[x].char == Glyphs::CONTINUATION && cols.cover?(x - 1)

            # A continuation is never at x = 0: set gives a glyph with no
            # room for its right half a blank instead.
            lead = row[x].char == Glyphs::CONTINUATION ? x - 1 : x
            style = yield row[lead].style
            row[lead] = row[lead].with(style:)
            row[lead + 1] = row[lead + 1].with(style:) if continuation?(row, lead + 1)
          end
        end
      end

      def cover?(x:, y:)
        x >= 0 && x < @width && y >= 0 && y < @height
      end

      # One line per row, plain text — no ANSI sequences. Use for content
      # and layout assertions in snapshot tests.
      def to_text_snapshot
        (0...@height).map { |y| row_text(y: y) }.join("\n")
      end

      # One line per row, with inline ANSI style transitions. Each row resets
      # style at the end so rows are independent. Use for visual assertions
      # including color.
      def to_ansi_snapshot
        (0...@height).map { |y| ansi_row(y) }.join("\n")
      end

      private

      def continuation?(row, x) = x < @width && row[x].char == Glyphs::CONTINUATION

      # Cells first..last are about to be overwritten. A continuation at
      # `first` loses its glyph at first - 1; a glyph at `last` loses its
      # continuation at last + 1. Blank whichever half is left behind.
      def release_orphans(row:, first:, last:)
        row[first - 1] = row[first - 1].with(char: " ") if first.positive? && row[first].char == Glyphs::CONTINUATION
        return unless last + 1 < @width && row[last + 1].char == Glyphs::CONTINUATION

        row[last + 1] = row[last + 1].with(char: " ")
      end

      def ansi_row(y)
        out = +""
        prev = nil
        @cells[y].each do |cell|
          out << style_diff(prev: prev, style: cell.style)
          out << cell.char
          prev = cell.style
        end
        out << Seq::RESET unless prev.nil? || prev.empty?
        out
      end

      def style_diff(prev:, style:)
        return "" if prev == style

        out = +""
        out << Seq::RESET if prev && !prev.empty?
        out << Seq::BOLD      if style.bold
        out << Seq::DIM       if style.dim
        out << Seq::ITALIC    if style.italic
        out << Seq::UNDERLINE if style.underline
        out << Color.to_escape(style.fg, capability: :truecolor, base: 38) if style.fg
        out << Color.to_escape(style.bg, capability: :truecolor, base: 48) if style.bg
        out
      end
    end
  end
end
