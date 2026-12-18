# frozen_string_literal: true

module Thaum
  class TextArea
    # The text as the view lays it out: each logical line is one or more
    # Rows, and this is the whole mapping between (line, cluster index) and
    # (row index, display column within the row). Rendering, vertical
    # movement, Home/End, clicks and scrolling all go through it.
    #
    # A snapshot: TextArea builds a new one whenever the text or the view
    # width changes. Without a width (before the first render) or with
    # wrap: :none, each line is a single row.
    #
    # Wrapping fills rows greedily by display width. A cluster that does not
    # fit starts the next row, so a wide character never splits, and every
    # row holds at least one cluster. :word breaks after the last whitespace
    # on the row instead, if there is one, and lets whitespace hang past the
    # edge rather than start a row with it, so a word wider than the view is
    # char-broken. That is Canvas's word-wrap rule (break at spaces, measure
    # in display columns), but every cluster is kept so positions map back.
    class VisualRows
      # Clusters start...stop of logical line +line+. A cursor index equal to
      # a row boundary belongs to the start of the later row.
      Row = Data.define(:line, :start, :stop)

      SPACE = /\A[[:space:]]+\z/

      attr_reader :rows

      def initialize(lines, wrap:, width:)
        @clusters = lines.map(&:grapheme_clusters)
        @wrap     = width ? wrap : :none
        @width    = width
        @rows     = []
        @first    = [] # index into rows of each line's first row
        @clusters.each_with_index { |parts, line| add_line(line, parts) }
      end

      def [](index) = @rows[index]

      def length = @rows.length

      # Row indices of +line+, an inclusive range.
      def rows_of(line) = @first[line]..((@first[line + 1] || @rows.length) - 1)

      def last_row_of_line?(index) = index == rows_of(@rows[index].line).last

      # [row index, display column within the row] of cluster +col+ on +line+.
      def visual_position(line, col)
        index = rows_of(line).reverse_each.find { |i| @rows[i].start <= col }
        [index, width_of(line, @rows[index].start...col)]
      end

      # [line, cluster] at display column +x+ of row +index+: the cluster whose
      # start is the last at or before +x+, so a column inside a wide
      # character lands before it. Past the row's end the cursor goes to the
      # row's end, or, when that end is the next row's start, before the
      # row's last cluster so it stays on this row.
      def logical_position(index, x)
        row    = @rows[index]
        parts  = @clusters[row.line][row.start...row.stop]
        used   = 0
        offset = parts.index { |c| (used += Thaum.display_width(c)) > x } || parts.length
        offset = [offset, parts.length - 1].min unless last_row_of_line?(index)
        [row.line, row.start + offset]
      end

      # The part of +row+ inside display columns left...left + width, and
      # the x to draw it at. A wide character straddling the left edge is
      # dropped and the rest keeps its true column, so it lines up with the
      # cursor. +left+ is 0 when wrapping: there is no horizontal scroll.
      def slice(row, left:, width:)
        col = 0
        x   = nil
        out = +""
        @clusters[row.line][row.start...row.stop].each do |c|
          w = Thaum.display_width(c)
          if col >= left
            break if col + w > left + width

            x ||= col - left
            out << c
          end
          col += w
        end
        [x || 0, out]
      end

      private

      def width_of(line, range) = Thaum.display_width(@clusters[line][range].join)

      def add_line(line, parts)
        @first << @rows.length
        starts = @wrap == :none ? [0] : row_starts(parts)
        starts.each_with_index do |start, i|
          @rows << Row.new(line: line, start: start, stop: starts[i + 1] || parts.length)
        end
      end

      # Cluster indices where each row of a line starts. A line whose last
      # row is full gets an empty row after it, so the cursor at its end has
      # a cell to sit in.
      def row_starts(parts)
        starts = [0]
        used   = 0
        @after_space = nil
        parts.each_with_index do |c, i|
          used = place(parts, starts, used, c, i)
        end
        starts << parts.length if used >= @width && parts.length > starts.last
        starts
      end

      # Adds cluster +c+ (index +i+) to the current row, starting a new row
      # first if it does not fit. Returns the current row's width.
      def place(parts, starts, used, c, i)
        w = Thaum.display_width(c)
        if @wrap == :word && c.match?(SPACE)
          @after_space = i + 1
          return used + w
        end
        return used + w unless used + w > @width && i > starts.last

        starts << break_at(starts.last, i)
        @after_space = nil
        carried = Thaum.display_width(parts[starts.last...i].join)
        return carried + w unless carried + w > @width && i > starts.last

        starts << i # the word carried past the space still overflows
        w
      end

      # Where the row that cluster +i+ overflows should end: after its last
      # whitespace under :word, else just before +i+. The word carried to the
      # new row may still not fit with +i+; place then breaks again before +i+.
      def break_at(row_start, i)
        @after_space && @after_space > row_start ? @after_space : i
      end
    end
  end
end
