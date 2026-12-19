# frozen_string_literal: true

module Thaum
  # A rectangular view into a Buffer that translates local coordinates to buffer coordinates.
  module Rendering
    class Canvas
      # 0.2 names => their new key. border(style:) warns once for each, while
      # BORDERS also keeps them as plain entries so direct readers still work.
      # Both go at 1.0.
      DEPRECATED_BORDERS = { single: :light, thick: :heavy }.freeze

      # Keys follow Unicode's names for the lines (BOX DRAWINGS LIGHT, HEAVY, DOUBLE ...).
      BORDERS = {
        light:   { tl: "┌", tr: "┐", bl: "└", br: "┘", h: "─", v: "│" },
        rounded: { tl: "╭", tr: "╮", bl: "╰", br: "╯", h: "─", v: "│" },
        double:  { tl: "╔", tr: "╗", bl: "╚", br: "╝", h: "═", v: "║" },
        heavy:   { tl: "┏", tr: "┓", bl: "┗", br: "┛", h: "━", v: "┃" },
        # Dashed + dotted reuse the light corner glyphs — Unicode does not
        # define dashed corners. The horizontal/vertical runs use 2-dash
        # (dashed) or 4-dash (dotted, denser-looking) light glyphs.
        dashed:  { tl: "┌", tr: "┐", bl: "└", br: "┘", h: "╌", v: "╎" },
        dotted:  { tl: "┌", tr: "┐", bl: "└", br: "┘", h: "┈", v: "┊" },
        ascii:   { tl: "+", tr: "+", bl: "+", br: "+", h: "-", v: "|" }
      }.then { |borders| borders.merge(DEPRECATED_BORDERS.transform_values { |new| borders.fetch(new) }) }.freeze

      attr_reader :rect

      def initialize(buffer:, rect:)
        @buffer = buffer
        @rect   = rect
      end

      def x      = @rect.x
      def y      = @rect.y
      def width  = @rect.width
      def height = @rect.height

      # Fills the local region (x, y, width, height), clipped to this canvas.
      # highlight: true or false sets Style#highlight; nil keeps each cell's.
      # char must be one grapheme cluster one column wide; anything else ("",
      # a lone combining mark, a wide glyph, several clusters) fills with " ".
      def fill(char: " ", fg: nil, bg: nil, x: 0, y: 0, width: @rect.width, height: @rect.height, highlight: nil)
        char = fill_char(char)
        cols = [x, 0].max...[x + width, @rect.width].min
        rows = [y, 0].max...[y + height, @rect.height].min
        rows.each do |ly|
          cols.each do |lx|
            cx = @rect.x + lx
            cy = @rect.y + ly
            @buffer.set(x: cx, y: cy, char: char,
                        style: blend_style(cx: cx, cy: cy, fg: fg, bg: bg, highlight: highlight))
          end
        end
      end

      # Draws text at local (x, y). Content is laid out per grapheme cluster
      # and clipped to this canvas on every side. Control characters are
      # replaced with visible placeholders (see Glyphs.sanitize) so content
      # can never write raw escape sequences to the terminal.

      def text(content:, fg: nil, bg: nil, x: 0, y: 0, align: :left, wrap: :none, highlight: nil, **_opts)
        if content.is_a?(Array)
          draw_styled_runs(runs: content, x: x, y: y, align: align)
        else
          draw_string_text(content: content.to_s, x: x, y: y, align: align, wrap: wrap,
                           style: { fg: fg, bg: bg, highlight: highlight })
        end
      end

      def cursor(x:, y:)
        @buffer.cursor = [@rect.x + x, @rect.y + y]
      end

      # Draws a box around the perimeter and returns the inset canvas (w-2 × h-2)
      # so callers can render contents inside. style is one of BORDERS' keys.
      def border(fg: nil, bg: nil, style: :light)
        chars = border_chars(style)
        return inset(1) if @rect.width < 2 || @rect.height < 2

        draw_border(chars: chars, fg: fg, bg: bg)
        inset(1)
      end

      def measure(content:, wrap: :none, width: @rect.width)
        lines = layout_lines(content: content.to_s, wrap: wrap, width: width)
        { width: lines.map { |line| Glyphs.string_width(line) }.max || 0, height: lines.size }
      end

      def row(n)
        return nil if n.negative? || n >= @rect.height

        child_canvas(Rect.new(x: @rect.x, y: @rect.y + n, width: @rect.width, height: 1))
      end

      # rect is in local coordinates (relative to this canvas's origin).
      def sub(rect:)
        child_canvas(Rect.new(x: @rect.x + rect.x, y: @rect.y + rect.y, width: rect.width, height: rect.height))
      end

      # top/bottom/left/right clamp n to the canvas, so the edge canvas never
      # reaches past it: n beyond the size gives the whole canvas, and a
      # negative n an empty one.
      def top(n)
        child_canvas(Rect.new(x: @rect.x, y: @rect.y, width: @rect.width, height: n.clamp(0, @rect.height)))
      end

      def bottom(n)
        n = n.clamp(0, @rect.height)
        child_canvas(Rect.new(x: @rect.x, y: @rect.y + @rect.height - n, width: @rect.width, height: n))
      end

      def left(n)
        child_canvas(Rect.new(x: @rect.x, y: @rect.y, width: n.clamp(0, @rect.width), height: @rect.height))
      end

      def right(n)
        n = n.clamp(0, @rect.width)
        child_canvas(Rect.new(x: @rect.x + @rect.width - n, y: @rect.y, width: n, height: @rect.height))
      end

      # An inset larger than the canvas gives an empty canvas, not a negative size.
      def inset(n_or_opts)
        if n_or_opts.is_a?(Integer)
          n = n_or_opts
          child_canvas(Rect.new(x: @rect.x + n, y: @rect.y + n, width: [@rect.width - (n * 2), 0].max,
                                height: [@rect.height - (n * 2), 0].max))
        else
          t = n_or_opts[:top]    || 0
          r = n_or_opts[:right]  || 0
          b = n_or_opts[:bottom] || 0
          l = n_or_opts[:left]   || 0
          child_canvas(Rect.new(x: @rect.x + l, y: @rect.y + t, width: [@rect.width - l - r, 0].max,
                                height: [@rect.height - t - b, 0].max))
        end
      end

      private

      def child_canvas(rect) = Canvas.new(buffer: @buffer, rect: rect)

      # char, sanitized, if it is exactly one cluster one column wide, else
      # " ". The renderer writes each cell's char as is, so a cell holding 0
      # or 2 columns would put the rest of the row in the wrong columns.
      def fill_char(char)
        char = Glyphs.sanitize(char)
        return char if char.ascii_only? && char.length == 1

        clusters = char.each_grapheme_cluster.first(2)
        clusters.size == 1 && Glyphs.width(char) == 1 ? char : " "
      end

      # BORDERS' entry for style, accepting a deprecated name with a warning.
      def border_chars(style)
        if (renamed = DEPRECATED_BORDERS[style])
          Thaum.warn_deprecated("border style #{style.inspect} is deprecated, use #{renamed.inspect}")
          style = renamed
        end
        BORDERS.fetch(style) { raise ArgumentError, "unknown border style: #{style.inspect}" }
      end

      def draw_border(chars:, fg:, bg:)
        w = @rect.width
        h = @rect.height
        top = "#{chars[:tl]}#{chars[:h] * (w - 2)}#{chars[:tr]}"
        bot = "#{chars[:bl]}#{chars[:h] * (w - 2)}#{chars[:br]}"
        text(content: top, y: 0,     fg: fg, bg: bg)
        text(content: bot, y: h - 1, fg: fg, bg: bg)
        (1..(h - 2)).each do |row_y|
          text(content: chars[:v], x: 0,     y: row_y, fg: fg, bg: bg)
          text(content: chars[:v], x: w - 1, y: row_y, fg: fg, bg: bg)
        end
      end

      # wrap: :none keeps the content on one line, so a newline in it is
      # sanitized to a placeholder. Any other wrap mode breaks on newlines
      # and whitespace first, then sanitizes what is left.
      def layout_lines(content:, wrap:, width:)
        return [Glyphs.sanitize(content)] if wrap == :none

        wrap_lines(text: content, width: width)
      end

      def draw_string_text(content:, x:, y:, align:, wrap:, style:)
        lines = layout_lines(content: content, wrap: wrap, width: @rect.width - x)

        lines.each_with_index do |line, dy|
          row_y = y + dy
          next if row_y.negative?
          break if row_y >= @rect.height

          cy = @rect.y + row_y
          bx = align_offset(line: line, available_width: @rect.width - x, align: align, x: x)
          draw_clusters(str: line, bx: bx, cy: cy) { |cx| blend_style(cx: cx, cy: cy, **style) }
        end
      end

      # Writes str's clusters left to right from buffer column bx on buffer
      # row cy, keeping only those that fit wholly inside this canvas: a wide
      # glyph straddling either edge is dropped. The block gives each glyph's
      # style. Returns the column after the last cluster considered.
      def draw_clusters(str:, bx:, cy:)
        right_edge = @rect.x + @rect.width
        Glyphs.each_cluster(str) do |cluster, w|
          break if bx + w > right_edge

          @buffer.set(x: bx, y: cy, char: cluster, style: yield(bx)) if bx >= @rect.x
          bx += w
        end
        bx
      end

      # Compose a Style by overlaying explicitly-set fg/bg onto the cell's
      # current style. nil means "inherit." This makes layered draws compose:
      # fill bg, then text fg, keeps bg. Per DECISIONS.md 2026-06-10.
      def blend_style(cx:, cy:, fg:, bg:, highlight: nil)
        return nil if fg.nil? && bg.nil? && highlight.nil?
        return Style.new(fg: fg, bg: bg, highlight: highlight || false) unless @buffer.cover?(x: cx, y: cy)

        existing = @buffer.cell(x: cx, y: cy).style
        existing.with(fg: fg || existing.fg, bg: bg || existing.bg,
                      highlight: highlight.nil? ? existing.highlight : highlight)
      end

      def draw_styled_runs(runs:, x:, y:, align:)
        return if y.negative? || y >= @rect.height

        runs    = runs.map { |str, style| [Glyphs.sanitize(str.to_s), style] }
        total_w = runs.sum { |str, _style| Glyphs.string_width(str) }
        bx = case align
             when :center then @rect.x + [(@rect.width - total_w) / 2, 0].max
             when :right  then @rect.x + [@rect.width - total_w, 0].max
             else              @rect.x + x
             end
        row_y = @rect.y + y
        right_edge = @rect.x + @rect.width

        runs.each do |str, style|
          bx = draw_clusters(str: str, bx: bx, cy: row_y) { style }
          break if bx >= right_edge
        end
      end

      def align_offset(line:, available_width:, align:, x:)
        # Origin of the content area is @rect.x + x; alignment is relative to
        # available_width (the offset content area), so center/right add x too.
        case align
        when :center then @rect.x + x + [(available_width - Glyphs.string_width(line)) / 2, 0].max
        when :right  then @rect.x + x + [available_width - Glyphs.string_width(line), 0].max
        else              @rect.x + x # :left
        end
      end

      def wrap_lines(text:, width:)
        text = Glyphs.utf8(text)
        return [text] if width <= 0

        lines = []
        text.each_line(chomp: true) do |para|
          words = para.split.map { |word| Glyphs.sanitize(word) }
          line  = +""
          words.each do |word|
            if line.empty?
              line << word
            elsif Glyphs.string_width(line) + 1 + Glyphs.string_width(word) <= width
              line << " " << word
            else
              lines << line
              line = +word
            end
          end
          lines << line
        end
        lines.empty? ? [""] : lines
      end
    end
  end
end
