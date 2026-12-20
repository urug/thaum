# frozen_string_literal: true

module Thaum
  # A line (or wrapped block) of text. Paints its whole rect with `bg:`
  # and draws the content in `fg:`, so a label can sit on a colored
  # surface. Each takes a theme token such as `:bar_bg` or a raw color,
  # and defaults to `theme.bg` / `theme.fg`.
  class Text
    include Sigil

    # Reactive: a `content` set off the input path — from a timer callback
    # or an Action, where nothing auto-dirties — must repaint itself.
    rerenders_on :content

    def initialize(content:, align: :left, wrap: :none, bg: nil, fg: nil)
      @content = content
      @align   = align
      @wrap    = wrap
      @bg      = Theme.check_color!(bg, name: "Text bg:")
      @fg      = Theme.check_color!(fg, name: "Text fg:")
    end

    def focusable? = false

    # As wide as its longest line and as tall as its lines, wrapped (with
    # wrap:) to the width offered. See region(height: :content).
    def content_size(width:, **)
      resolved = content.respond_to?(:call) ? content.call : content
      scratch  = Rendering::Canvas.new(buffer: nil, rect: Rect.new(x: 0, y: 0, width: width, height: 1))
      scratch.measure(content: resolved.to_s, wrap: @wrap, width: width)
    end

    def render(canvas:, theme:)
      resolved = content.respond_to?(:call) ? content.call : content
      canvas.fill(bg: theme.resolve(@bg) || theme.bg)
      canvas.text(content: resolved.to_s, fg: theme.resolve(@fg) || theme.fg, align: @align, wrap: @wrap)
    end
  end
end
