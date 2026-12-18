# frozen_string_literal: true

module Thaum
  # A stock Octagram that draws a border, with an optional title in its top
  # edge, around one child (a Sigil or a Layout). While any Sigil inside the
  # Panel has focus, the border and title are drawn in theme.accent with
  # highlight, so the focused Panel stays visible at 16 colors and none.
  #
  #   Thaum::Panel.new(child: list, title: "Files", weight: :heavy, padding: 1)
  #
  # weight: is :light, :heavy or :double. padding: is the number of blank
  # cells between the border and the child, on every side.
  #
  # Junctions: box-drawing glyphs merge only where two borders land on the
  # same cell, and Layout regions never overlap. A Panel placed right of (or
  # below) another one passes join: :left (or :top, or both): it then draws
  # that side of its border one cell outside its own rect, on top of the
  # neighbor's edge, so the two merge into ┬ ├ ┼ …, and its child starts
  # right after the shared edge. On a merged cell the Panel painted later
  # sets the style, so a focused Panel's shared edge takes its neighbor's
  # color when the neighbor is painted after it.
  class Panel
    include Octagram

    WEIGHTS = { light: :single, heavy: :thick, double: :double }.freeze
    JOIN_SIDES = %i[left top].freeze

    attr_reader :child, :title, :weight, :padding, :join

    def initialize(child:, title: nil, weight: :light, padding: 0, join: [])
      @child   = child
      @title   = title
      @weight  = weight
      @padding = padding
      @join    = Array(join)
      validate!
    end

    def title=(value)
      return if value == @title

      @title = value
      @thaum_app&.request_render
    end

    def partition
      vertical { region(height: :fill) { @child } }
    end

    # A joined side's border lies outside the rect, so nothing to inset there.
    def partition_inset
      {
        top:    edge(:top) + @padding,
        left:   edge(:left) + @padding,
        bottom: 1 + @padding,
        right:  1 + @padding
      }
    end

    # Only box glyphs go on a joined edge. That edge is the neighbor's
    # border, and Buffer#set merges box glyphs but lets any other glyph
    # (a fill's space included) replace one, which would erase the
    # neighbor's line. So the fill covers the interior only, never the frame.
    def render(canvas:, theme:)
      lit   = focus_within?
      frame = canvas.inset(left: edge(:left) - 1, top: edge(:top) - 1)
      inner = frame.border(fg: lit ? theme.accent : theme.border, style: WEIGHTS.fetch(@weight), highlight: lit)
      inner.fill(bg: theme.bg)
      draw_title(frame: frame, theme: theme, lit: lit)
    end

    # True while the focused Sigil is inside this Panel.
    def focus_within?
      focused = @thaum_app&.focused_sigil
      !focused.nil? && (subtree_leaves || []).include?(focused)
    end

    private

    def validate!
      unless WEIGHTS.key?(@weight)
        raise ArgumentError, "unknown weight #{@weight.inspect} (use #{WEIGHTS.keys.map(&:inspect).join(', ')})"
      end
      raise ArgumentError, "padding must be a non-negative Integer" unless @padding.is_a?(Integer) && @padding >= 0

      bad = @join - JOIN_SIDES
      raise ArgumentError, "unknown join side #{bad.first.inspect} (use :left, :top)" unless bad.empty?
    end

    def edge(side) = @join.include?(side) ? 0 : 1

    # Clipped to the top edge between the corners, so an over-long or wide
    # title can never overwrite them. Canvas#text sanitizes the content.
    def draw_title(frame:, theme:, lit:)
      return if @title.nil? || @title.to_s.empty?

      slot = frame.sub(rect: Rect.new(x: 1, y: 0, width: [frame.width - 2, 0].max, height: 1))
      slot.text(content: " #{@title} ", fg: lit ? theme.accent : theme.fg, highlight: lit)
    end
  end
end
