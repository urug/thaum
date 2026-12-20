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
  # square off (╮ → ┬) and its outer corners stay round. An arm a
  # neighbor's line adds to the seam is drawn in the neighbor's style
  # (light beside heavy: ┬ → ┮). Unicode has no heavy+double glyphs, so
  # there the heavy segments are drawn light (╨ in a heavy edge); where an
  # axis would still mix light and double, the tee keeps this Panel's style.
  # The other Panel draws no line on that side, and its child starts at
  # its first column or ends at its last row.
  #
  # Seams don't have to line up as a grid. Where a neighbor's line ends
  # against the middle of a seam this Panel draws (two Panels above one
  # full-width Panel), this Panel puts the tee (┴, ├) in its own edge: it
  # reads the rects of the joined Panels that touch its side (#neighbors)
  # at render time, so the tee follows the seam through every resize.
  #
  # A seam is accented when either Panel has focus: the Panel that draws
  # it accents the cells that lie on a focused neighbor's outline.
  #
  # Opting in on one side only draws the shared edge twice (┌──┐──┐). After
  # each partition the tree is checked and a one-sided join is logged once
  # through Thaum.warn_internal (see Panel::JoinCheck).
  class Panel
    include Octagram

    # Canvas::BORDERS keys whose edges merge into tees. Dashed, dotted and
    # ascii edges are not box-drawing segments, so a seam would overwrite
    # their corners.
    STYLES = %i[light heavy double rounded].freeze
    JOIN_SIDES = %i[left right top bottom].freeze
    OPPOSITE = { left: :right, right: :left, top: :bottom, bottom: :top }.freeze
    # [top/bottom: across y, along x], [left/right: across x, along y].
    SIDE_AXES = { top: %i[y x], bottom: %i[y x], left: %i[x y], right: %i[x y] }.freeze
    # Rendering::BoxDrawing segment weight of each style's lines.
    LINE_WEIGHTS = { light: 1, rounded: 1, heavy: 2, double: 3 }.freeze
    # Index of the up and right segments in a BoxDrawing signature.
    ARM_SEGMENTS = { top: 0, right: 3 }.freeze
    private_constant :SIDE_AXES, :LINE_WEIGHTS, :ARM_SEGMENTS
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
      draw_frame(canvas: canvas, theme: theme, lit: lit)
      draw_title(canvas: canvas, theme: theme, lit: lit)
    end

    # The other Panels in this Panel's tree (the App's, or an overlay's;
    # never across them) whose rect touches its +side+
    # and shares some of its length, joined or not. Read from the live
    # tree, so a Panel that repartition removed never counts; [] before
    # this Panel has an App and a rect.
    def abutting(side)
      return [] if @thaum_app.nil? || @rect.nil?

      tree_panels.select do |other|
        other.is_a?(Panel) && !other.equal?(self) && !other.rect.nil? && abuts?(other.rect, side)
      end
    end

    # Every Octagram in this Panel's tree: its root's, the App's when it has
    # none of its own.
    def tree_panels = (thaum_root || @thaum_app).thaum_collect_octagrams

    # The abutting Panels that join back across +side+: the ones whose
    # lines this Panel's seam on that side meets.
    def neighbors(side) = abutting(side).select { |other| other.join.include?(OPPOSITE.fetch(side)) }

    # True the first time it is asked for a side, false after: the join
    # check (Panel::JoinCheck) logs each one-sided join once for this
    # Panel's lifetime, however many partitions see it.
    def first_join_warning?(side)
      @warned_joins ||= []
      return false if @warned_joins.include?(side)

      @warned_joins << side
      true
    end

    # True while the focused Sigil is inside this Panel.
    def focus_within?
      focused = @thaum_app&.focused_sigil
      !focused.nil? && (thaum_subtree_leaves || []).include?(focused)
    end

    protected

    # True when this Panel has a rect of at least 2x2, the smallest that
    # render draws a border in.
    def bordered? = !@rect.nil? && @rect.width >= 2 && @rect.height >= 2

    # The rect this Panel's outline traces, in screen cells: its own rect,
    # plus the seam its neighbor draws on a :left or :bottom join.
    def outline_rect
      grow_left = drawn?(:left) ? 0 : 1
      grow_down = drawn?(:bottom) ? 0 : 1
      Rect.new(x: @rect.x - grow_left, y: @rect.y, width: @rect.width + grow_left, height: @rect.height + grow_down)
    end

    # Absolute positions, along +axis+, of the lines this Panel draws across
    # it: the columns of its vertical edges for :x, the rows of its
    # horizontal ones for :y. The top and right edges are always drawn;
    # below 2x2, render draws no border, so there are none.
    def edge_lines(axis)
      return [] unless bordered?

      first, last = span(@rect, axis)
      if axis == :x
        drawn?(:left) ? [first, last - 1] : [last - 1]
      else
        drawn?(:bottom) ? [first, last - 1] : [first]
      end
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

    # Each glyph is accented while this Panel has focus, or when it lies
    # on a focused neighbor's outline (a seam this Panel draws for both).
    def draw_frame(canvas:, theme:, lit:)
      outlines = lit ? [] : neighbor_outlines
      frame_glyphs(canvas.width, canvas.height).each do |x, y, glyph|
        on = lit || outlines.any? { |o| on_outline?(o, canvas.x + x, canvas.y + y) }
        canvas.text(content: glyph, x: x, y: y, fg: on ? theme.accent : theme.border, highlight: on)
      end
    end

    # Seams are drawn by one Panel only, so a focused neighbor's outline
    # can run over this Panel's cells. The Panels enclosing the focused
    # Sigil are its thaum_handler_parent chain; those that are joined Panels
    # give the outlines this Panel accents where it draws on them. A Panel
    # below 2x2 draws no border, so it has no outline to continue.
    def neighbor_outlines
      node = @thaum_app&.focused_sigil&.thaum_handler_parent
      outlines = []
      while node.is_a?(Octagram)
        outlines << node.outline_rect if node.is_a?(Panel) && node.bordered? && !node.join.empty?
        node = node.thaum_handler_parent
      end
      outlines
    end

    def on_outline?(outline, x, y)
      x0 = outline.x
      y0 = outline.y
      x1 = x0 + outline.width - 1
      y1 = y0 + outline.height - 1
      return false unless x.between?(x0, x1) && y.between?(y0, y1)

      [x0, x1].include?(x) || [y0, y1].include?(y)
    end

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

    # Arms where a neighbor's edge meets a seam this Panel draws: up arms
    # on a :top seam where a Panel above has a vertical line, east arms on
    # a :right seam where a Panel to the right has a horizontal one. Both
    # come from the neighbors' rects, so they land mid-edge as well as on
    # the corners, and a corner nothing continues from stays a ┬ or ├.
    # Each arm is drawn in the style of the neighbor whose line it
    # continues, as the whole glyph for its cell, merged over the border
    # glyph beneath (see #arm_glyph).
    def tee_cells(w, h, chars)
      cell_arms(w, h).map do |(x, y), arms|
        [x, y, arm_glyph(border_glyph(x: x, y: y, w: w, h: h, chars: chars), arms)]
      end
    end

    # {[x, y] => [[side, weight], ...]}: the arms each seam cell gets. A
    # corner on both a :top and a :right seam gets two.
    def cell_arms(w, h)
      arms = Hash.new { |hash, cell| hash[cell] = [] }
      seam_arms(:top, w).each { |x, weight| arms[[x, 0]] << [:top, weight] }
      seam_arms(:right, h).each { |y, weight| arms[[w - 1, y]] << [:right, weight] }
      arms
    end

    # The border glyph +base+ with +arms+ ([side, weight] pairs) added. A
    # mix Unicode has no glyph for, even with heavy drawn light, draws the
    # arms in this Panel's own style instead.
    def arm_glyph(base, arms)
      segments = Rendering::BoxDrawing::SEGMENTS.fetch(base).dup
      arms.each do |side, weight|
        at = ARM_SEGMENTS.fetch(side)
        segments[at] = [segments[at], weight].max
      end
      own = LINE_WEIGHTS.fetch(@style)
      Rendering::BoxDrawing.glyph(segments) || Rendering::BoxDrawing.glyph(segments.map { |w| w.zero? ? 0 : own })
    end

    # {offset => weight} along the +side+ seam (columns of the top edge,
    # rows of the right edge) where a neighbor's perpendicular line lands,
    # with the weight of that neighbor's style.
    def seam_arms(side, length)
      lines = seam_lines(side)
      return {} if lines.empty?

      origin = span(@rect, side == :top ? :x : :y).first
      lines.each_with_object({}) do |(at, weight), arms|
        offset = at - origin
        arms[offset] = [arms.fetch(offset, 0), weight].max if offset.between?(0, length - 1)
      end
    end

    # [position, weight] of each neighbor line that meets the +side+ seam.
    def seam_lines(side)
      return [] unless @join.include?(side)

      axis = side == :top ? :x : :y
      neighbors(side).flat_map do |panel|
        weight = LINE_WEIGHTS.fetch(panel.style)
        panel.edge_lines(axis).map { |at| [at, weight] }
      end
    end

    # +other+ touches this Panel's +side+ and shares some of its length.
    def abuts?(other, side)
      across, along = SIDE_AXES.fetch(side)
      mine   = span(@rect, across)
      theirs = span(other, across)
      touching = %i[top left].include?(side) ? theirs.last == mine.first : mine.last == theirs.first
      touching && overlap?(span(@rect, along), span(other, along))
    end

    # [first, last) cells of +rect+ along +axis+.
    def span(rect, axis)
      return if rect.nil?

      axis == :x ? [rect.x, rect.x + rect.width] : [rect.y, rect.y + rect.height]
    end

    # Empty spans share no length with anything.
    def overlap?((a0, a1), (b0, b1)) = a0 < a1 && b0 < b1 && a0 < b1 && b0 < a1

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
