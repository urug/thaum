# frozen_string_literal: true

module Thaum
  # Blank fill for padding and filler regions. Paints its whole rect with
  # `theme.bg` by default, or with `bg:`: a theme token (`:bar_bg`) or a
  # raw color (`"#1e1e2e"`). See Theme.check_color!. Not focusable, and
  # leaves mouse events to the Sigil defaults.
  class Spacer
    include Sigil

    def initialize(bg: nil)
      @bg = Theme.check_color!(bg, name: "Spacer bg:") || :bg
    end

    def focusable? = false

    def render(canvas:, theme:)
      canvas.fill(bg: theme.resolve(@bg))
    end
  end
end
