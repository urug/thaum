# frozen_string_literal: true

module Thaum
  # Horizontal progress bar. Two modes:
  # - determinate (default): `value` is 0.0..1.0, fills proportionally.
  # - indeterminate: a fixed-width block walks across the bar on each tick.
  # Non-focusable.
  #
  # label: is drawn centered over the bar: a String, or :percent for the
  # value as a whole percentage, rounded down. Each of its cells takes the
  # color that reads on what is under it, the fill or the empty track.
  #
  #   Thaum::ProgressBar.new(value: 0.4, label: :percent)   # "40%"
  class ProgressBar
    include Sigil

    INDETERMINATE_BLOCK_WIDTH = 6
    INDETERMINATE_INTERVAL    = 0.1

    rerenders_on :value
    attr_reader  :indeterminate, :label

    def initialize(value: 0.0, indeterminate: false, label: nil)
      @value         = value
      @label         = check_label!(label)
      @indeterminate = indeterminate
      @offset        = 0
      @elapsed       = 0.0
    end

    # One row, of any width. See region(height: :content).
    def content_size(**) = { width: nil, height: 1 }

    def focusable? = false
    def indeterminate? = @indeterminate

    def label=(value)
      return if value == @label

      @label = check_label!(value)
      request_render
    end

    def on_tick(event)
      return unless indeterminate?

      @elapsed += event.delta
      advanced = false
      while @elapsed >= INDETERMINATE_INTERVAL
        @elapsed -= INDETERMINATE_INTERVAL
        @offset += 1
        advanced = true
      end
      request_render if advanced
    end

    def render(canvas:, theme:)
      canvas.fill(bg: theme.bg)
      filled = if indeterminate?
                 render_indeterminate(canvas: canvas, theme: theme)
               else
                 render_determinate(canvas: canvas, theme: theme)
               end
      draw_label(canvas: canvas, theme: theme, filled: filled) if @label
    end

    private

    def check_label!(value)
      return value if value.nil? || value.is_a?(String) || value == :percent

      raise ArgumentError, "ProgressBar label: must be a String, :percent or nil, got #{value.inspect}"
    end

    def render_determinate(canvas:, theme:)
      filled = (@value.clamp(0.0, 1.0) * canvas.width).round
      canvas.fill(fg: theme.accent, bg: theme.accent, width: filled, highlight: true) if filled.positive?
      0...filled
    end

    def render_indeterminate(canvas:, theme:)
      span  = canvas.width + INDETERMINATE_BLOCK_WIDTH
      start = (@offset % span) - INDETERMINATE_BLOCK_WIDTH
      x     = [start, 0].max
      w     = [INDETERMINATE_BLOCK_WIDTH - (x - start), canvas.width - x].min
      canvas.fill(fg: theme.accent, bg: theme.accent, x: x, width: w, highlight: true) if w.positive?
      x...(x + w)
    end

    # Centered by display columns, on the middle row. A String wider than
    # the bar is clipped on the right, as Panel clips a title. :percent is
    # left out instead, since a clipped number reads as another number, and
    # on an indeterminate bar, which has no value to show. Each cluster is
    # styled by the column it starts on; on the fill it keeps the fill's
    # highlight, so at 16 colors and none it is reversed along with it. A
    # cell in a palette name (an ANSI theme's) is reversed at every color
    # depth, so its colors go in swapped and come out as the label on the
    # fill, not a hole in the bar.
    def draw_label(canvas:, theme:, filled:)
      text  = Rendering::Glyphs.sanitize(label_text)
      width = Rendering::Glyphs.string_width(text)
      return if @label == :percent && (indeterminate? || width > canvas.width)

      x = [(canvas.width - width) / 2, 0].max
      y = (canvas.height - 1) / 2
      on_fill = on_fill_fg(theme)
      Rendering::Glyphs.each_cluster(text) do |cluster, w|
        on = filled.cover?(x)
        fg, bg = on ? label_on_fill(on_fill, theme.accent) : [theme.fg, theme.bg]
        canvas.text(content: cluster, x: x, y: y, fg: fg, bg: bg, highlight: on)
        x += w
      end
    end

    # [fg, bg] for a label cell on the fill, swapped when the renderer will
    # reverse it whatever the color depth (see Renderer#reverse_highlight?).
    def label_on_fill(fg, fill)
      [fg, fill].any?(Symbol) ? [fill, fg] : [fg, fill]
    end

    # :percent rounds down, so 100% means done. Rounding to 9 places
    # first keeps float error (0.29 * 100 = 28.999...) from losing a point,
    # and the cap keeps it from carrying 0.999999999999 up to 100.
    def label_text
      return @label.to_s unless @label == :percent

      value   = @value.clamp(0.0, 1.0)
      percent = (value * 100).round(9).floor
      "#{value < 1.0 ? [percent, 99].min : percent}%"
    end

    # Whichever of theme.bg and theme.fg contrasts more with the fill
    # (theme.accent). bg, the inverse of the bar, unless fg reads better or
    # a color has no RGB to compare (:default).
    def on_fill_fg(theme)
      fill, bg, fg = [theme.accent, theme.bg, theme.fg].map { |color| comparable_hex(color) }
      return theme.bg unless fill && bg && fg

      ratio = ->(color) { Rendering::Color.contrast_ratio(hex_a: color, hex_b: fill) }
      ratio.call(fg) > ratio.call(bg) ? theme.fg : theme.bg
    end

    # A theme color as "#rrggbb": a hex as is, a [hex, fallback] pair by its
    # hex, a 16-color name by its VGA RGB; nil for :default.
    def comparable_hex(color)
      color = color.first if color.is_a?(Array)
      return color if Rendering::Color.hex?(color)

      rgb = Rendering::Color::ANSI_16.dig(color, :rgb)
      "##{rgb.map { |channel| channel.to_s(16).rjust(2, '0') }.join}" if rgb
    end
  end
end
