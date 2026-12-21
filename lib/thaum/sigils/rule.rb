# frozen_string_literal: true

module Thaum
  # A divider: a horizontal line across the middle row of its rect, or with
  # vertical: true a vertical one down the middle column. Not focusable.
  #
  #   Thaum::Rule.new                                    # ──────────
  #   Thaum::Rule.new(title: "Options", style: :double)  # ═══ Options ═══
  #   Thaum::Rule.new(title: "Logs", align: :left)       # ─ Logs ─────
  #
  # style: is any line style of Canvas#border (:light, :rounded, :double,
  # :heavy, :dashed, :dotted or :ascii). title: sits on a horizontal line,
  # padded with a space on each side, at align: :left, :center or :right,
  # one line glyph in from either end; a title too wide is clipped on the
  # right, as Panel clips its title. fg: colors the line, a theme token
  # (default :border) or a raw color, checked like Spacer's bg:; the title
  # is drawn in theme.fg.
  class Rule
    include Sigil

    # Canvas::BORDERS keys, less its deprecated aliases.
    STYLES = %i[light rounded double heavy dashed dotted ascii].freeze
    ALIGNS = %i[left center right].freeze
    private_constant :STYLES, :ALIGNS

    attr_reader :style, :title, :align

    def initialize(style: :light, title: nil, align: :center, vertical: false, fg: :border)
      @style    = check_style!(style)
      @title    = title
      @align    = check_align!(align)
      @vertical = vertical
      @fg       = Theme.check_color!(fg, name: "Rule fg:") || :border
      check_title!(title)
    end

    def focusable? = false
    def vertical?  = @vertical

    # One row of any width, or with vertical: one column of any height. See
    # region(height: :content).
    def content_size(**) = vertical? ? { width: 1, height: nil } : { width: nil, height: 1 }

    def title=(value)
      return if value == @title

      check_title!(value)
      @title = value
      request_render
    end

    def render(canvas:, theme:)
      canvas.fill(bg: theme.bg)
      vertical? ? draw_vertical(canvas: canvas, theme: theme) : draw_horizontal(canvas: canvas, theme: theme)
    end

    private

    def check_style!(style)
      return style if STYLES.include?(style)

      raise ArgumentError, "Rule style: must be one of #{STYLES.map(&:inspect).join(', ')}, got #{style.inspect}"
    end

    def check_title!(title)
      raise ArgumentError, "Rule title: is for a horizontal Rule, not vertical: true" if vertical? && title
    end

    def check_align!(align)
      return align if ALIGNS.include?(align)

      raise ArgumentError, "Rule align: must be :left, :center or :right, got #{align.inspect}"
    end

    def glyphs = Rendering::Canvas::BORDERS.fetch(@style)

    def draw_horizontal(canvas:, theme:)
      y = (canvas.height - 1) / 2
      canvas.text(content: glyphs[:h] * canvas.width, y: y, fg: theme.resolve(@fg))
      row = canvas.row(y) # nil when an exhausted :fill region leaves no rows
      draw_title(canvas: row, theme: theme) unless row.nil? || @title.nil? || @title.to_s.empty?
    end

    def draw_vertical(canvas:, theme:)
      x = (canvas.width - 1) / 2
      canvas.height.times { |y| canvas.text(content: glyphs[:v], x: x, y: y, fg: theme.resolve(@fg)) }
    end

    # Between the line's first and last columns, as Panel keeps its title
    # off the corners. The span is blanked first: Buffer#set merges box
    # glyphs, so a │ in the title would land on the line's ─ as ┼.
    def draw_title(canvas:, theme:)
      slot  = canvas.sub(rect: Rect.new(x: 1, y: 0, width: [canvas.width - 2, 0].max, height: 1))
      label = " #{@title} "
      width = [slot.measure(content: label)[:width], slot.width].min
      x     = { left: 0, center: (slot.width - width) / 2, right: slot.width - width }.fetch(@align)
      slot.fill(x: x, width: width)
      slot.text(content: label, x: x, fg: theme.fg)
    end
  end
end
