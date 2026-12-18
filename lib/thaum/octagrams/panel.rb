# frozen_string_literal: true

module Thaum
  # A stock Octagram that draws a border, with an optional title in its top
  # edge, around one child (a Sigil or a Layout). While any Sigil inside the
  # Panel has focus, the border and title are drawn in theme.accent with
  # highlight, so the focused Panel stays visible at 16 colors and none.
  #
  #   Thaum::Panel.new(child: list, title: "Files", style: :heavy, padding: 1)
  #
  # style: is :light, :heavy, :double or :rounded, named as in
  # Canvas#border. (weight: is its deprecated 0.3 spelling.) padding: is
  # the number of blank cells between the border and the child, on every
  # side.
  #
  # Junctions: box-drawing glyphs merge only where two borders land on the
  # same cell, and Layout regions never overlap, so neighbors opt in on both
  # sides of a seam and each Panel draws only inside its own rect. Panels
  # side by side pass join: :right (left one) and join: :left (right one);
  # stacked, join: :bottom (upper) and join: :top (lower). The left Panel
  # draws a vertical seam, and the lower Panel a horizontal one, so its
  # title sits on it; corners on a seam become tees (┐ → ┬, ┌ → ├, ┐ → ┼).
  # Rounded corners have no tee form, so a :rounded Panel's seam corners
  # square off (╮ → ┬) and its outer corners stay round.
  # The other Panel draws no line on that side, and its child starts at
  # its first column or ends at its last row.
  #
  # Joins meet corner to corner, so joined Panels must line up as a grid:
  # join: :bottom says the Panel below has the same left and right edges.
  # A seam that ends against the middle of another Panel's edge (two Panels
  # above one full-width Panel) cannot get its ┴: that cell is the other
  # Panel's, and it doesn't know where the seam is.
  class Panel
    include Octagram

    # Canvas::BORDERS keys whose edges merge into tees. Dashed, dotted and
    # ascii edges are not box-drawing segments, so a seam would overwrite
    # their corners.
    STYLES = %i[light heavy double rounded].freeze
    JOIN_SIDES = %i[left right top bottom].freeze
    # [edge row, edge column] of a border cell => Canvas::BORDERS key.
    GLYPH_KEYS = {
      %i[top left] => :tl, %i[top right] => :tr, %i[bottom left] => :bl, %i[bottom right] => :br,
      [:top, nil] => :h, [:bottom, nil] => :h, [nil, :left] => :v, [nil, :right] => :v
    }.freeze

    attr_reader :child, :title, :style, :padding, :join

    def initialize(child:, title: nil, style: nil, weight: nil, padding: 0, join: [])
      @child   = child
      @title   = title
      @style   = resolve_style(style: style, weight: weight)
      @padding = padding
      @join    = Array(join)
      validate!
    end

    # Deprecated 0.3 name for #style; removed at 1.0.
    def weight
      Thaum.warn_deprecated("Panel#weight is deprecated, use Panel#style")
      @style
    end

    def title=(value)
      return if value == @title

      @title = value
      @thaum_app&.request_render
    end

    def partition
      vertical { region(height: :fill) { @child } }
    end

    # A :left or :bottom join draws no line on that side: nothing to inset.
    def partition_inset
      {
        top:    1 + @padding,
        left:   edge(:left) + @padding,
        bottom: edge(:bottom) + @padding,
        right:  1 + @padding
      }
    end

    # Fills the whole rect, then draws the border. Every glyph goes on a
    # cell of this Panel's own rect: Buffer#set merges the tee arms into
    # the corners already drawn.
    def render(canvas:, theme:)
      canvas.fill(bg: theme.bg)
      return if canvas.width < 2 || canvas.height < 2

      lit = focus_within?
      frame_glyphs(canvas.width, canvas.height).each do |x, y, glyph|
        canvas.text(content: glyph, x: x, y: y, fg: lit ? theme.accent : theme.border, highlight: lit)
      end
      draw_title(canvas: canvas, theme: theme, lit: lit)
    end

    # True while the focused Sigil is inside this Panel.
    def focus_within?
      focused = @thaum_app&.focused_sigil
      !focused.nil? && (subtree_leaves || []).include?(focused)
    end

    private

    # weight: is the 0.3 spelling of style:, with the same values. nil
    # means not given, so callers can forward an absent option; anything
    # else, false included, is validated.
    def resolve_style(style:, weight:)
      return style.nil? ? :light : style if weight.nil?
      raise ArgumentError, "weight: and style: both given (weight: is deprecated, use style:)" unless style.nil?

      Thaum.warn_deprecated("Panel weight: is deprecated, use style:")
      weight
    end

    def validate!
      unless STYLES.include?(@style)
        raise ArgumentError, "unknown style #{@style.inspect} (use #{STYLES.map(&:inspect).join(', ')})"
      end
      raise ArgumentError, "padding must be a non-negative Integer" unless @padding.is_a?(Integer) && @padding >= 0

      bad = @join - JOIN_SIDES
      raise ArgumentError, "unknown join side #{bad.first.inspect} (use :left, :right, :top, :bottom)" unless bad.empty?
    end

    def edge(side) = @join.include?(side) ? 0 : 1
    def drawn?(side) = edge(side) == 1

    # [x, y, glyph] for the border, then for the tee arms to merge over it.
    def frame_glyphs(w, h)
      chars = Rendering::Canvas::BORDERS.fetch(@style)
      perimeter = (0...w).flat_map { |x| [[x, 0], [x, h - 1]] } + (0...h).flat_map { |y| [[0, y], [w - 1, y]] }
      border = perimeter.uniq.filter_map do |x, y|
        glyph = border_glyph(x: x, y: y, w: w, h: h, chars: chars)
        [x, y, glyph] if glyph
      end
      border + tee_cells(w, h, chars)
    end

    # The top and right edges are always drawn; the left and bottom ones
    # unless joined. nil for a perimeter cell on an undrawn edge.
    def border_glyph(x:, y:, w:, h:, chars:)
      chars[GLYPH_KEYS[[edge_row(y, h), edge_col(x, w)]]]
    end

    def edge_row(y, h)
      return :top if y.zero?

      :bottom if y == h - 1 && drawn?(:bottom)
    end

    def edge_col(x, w)
      return :left if x.zero? && drawn?(:left)

      :right if x == w - 1
    end

    # Arms that continue a seam's crossing edges, merged into the corners
    # drawn beneath: east across a :right seam, north across a :top one.
    # The arm is the edge glyph itself (─ │ ━ ┃ ═ ║): Unicode has no
    # double stub.
    def tee_cells(w, h, chars)
      cells = []
      if @join.include?(:right)
        cells << [w - 1, 0, chars[:h]]
        cells << [w - 1, h - 1, chars[:h]] if drawn?(:bottom)
      end
      if @join.include?(:top)
        cells << [0, 0, chars[:v]] if drawn?(:left)
        cells << [w - 1, 0, chars[:v]]
      end
      cells
    end

    # Between the corners on the top edge, so an over-long or wide title
    # never overwrites them. Canvas#text sanitizes the content. The span is
    # blanked first: Buffer#set merges box glyphs, so a │ in the title
    # would otherwise land on the edge's ─ as ┼.
    def draw_title(canvas:, theme:, lit:)
      return if @title.nil? || @title.to_s.empty?

      x0    = edge(:left)
      slot  = canvas.sub(rect: Rect.new(x: x0, y: 0, width: [canvas.width - 1 - x0, 0].max, height: 1))
      label = " #{@title} "
      slot.fill(width: slot.measure(content: label)[:width])
      slot.text(content: label, fg: lit ? theme.accent : theme.fg, highlight: lit)
    end
  end
end
