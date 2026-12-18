# frozen_string_literal: true

module Thaum
  # A line (or wrapped block) of text. Paints its whole rect with `bg:` —
  # a theme token such as `:bar_bg` or a raw color, `theme.bg` when
  # omitted — so a label can sit on a colored surface, then draws the
  # content in `theme.fg`.
  class Text
    include Sigil

    # Reactive: a `content` set off the input path — from a timer callback
    # or an Action, where nothing auto-dirties — must repaint itself.
    rerenders_on :content

    def initialize(content:, align: :left, wrap: :none, bg: nil)
      @content = content
      @align   = align
      @wrap    = wrap
      @bg      = Theme.check_color!(bg, name: "Text bg:")
    end

    def focusable? = false

    def render(canvas:, theme:)
      resolved = content.respond_to?(:call) ? content.call : content
      canvas.fill(bg: theme.resolve(@bg) || theme.bg)
      canvas.text(content: resolved.to_s, fg: theme.fg, align: @align, wrap: @wrap)
    end
  end
end
