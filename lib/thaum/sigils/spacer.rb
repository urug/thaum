# frozen_string_literal: true

module Thaum
  # Blank fill for padding and filler regions. Paints its whole rect with
  # a theme color: `theme.bg` by default, or the theme token named by
  # `bg:` (e.g. `:bar_bg`). Not focusable, and leaves mouse events to the
  # Sigil defaults.
  class Spacer
    include Sigil

    def initialize(bg: nil)
      unless bg.nil? || Theme.members.include?(bg)
        raise ArgumentError, "Spacer bg: must be a Theme token (#{Theme.members.join(', ')}), got #{bg.inspect}"
      end

      @bg = bg || :bg
    end

    def focusable? = false

    def render(canvas:, theme:)
      canvas.fill(bg: theme.public_send(@bg))
    end
  end
end
