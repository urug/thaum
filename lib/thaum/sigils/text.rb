# frozen_string_literal: true

module Thaum
  class Text
    include Sigil

    # Reactive: a `content` set off the input path — from a timer callback
    # or an Action, where nothing auto-dirties — must repaint itself.
    rerenders_on :content

    def initialize(content:, align: :left, wrap: :none)
      @content = content
      @align   = align
      @wrap    = wrap
    end

    def focusable? = false

    def render(canvas:, theme:)
      resolved = content.respond_to?(:call) ? content.call : content
      canvas.fill(bg: theme.bg)
      canvas.text(content: resolved.to_s, fg: theme.fg, align: @align, wrap: @wrap)
    end
  end
end
