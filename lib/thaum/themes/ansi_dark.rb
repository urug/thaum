# frozen_string_literal: true

# The terminal's own palette, for a dark background: no hex, so the app
# picks up however the user has themed the terminal. fg and bg are
# :default, the terminal's own text and background. Highlighted state
# (a selected row, an active tab, a hovered button) is drawn as reverse
# video, so it shows whatever the palette; selection is :default on
# :default, the terminal's colors swapped. The bright colors read better
# on a dark background. After Textual's ansi-dark.
Thaum::Themes.register(
  ansi_dark: {
    bg:           :default,
    fg:           :default,
    accent:       :bright_blue,
    border:       :bright_black,
    dim:          :bright_black,
    selection:    :default,
    selection_fg: :default,
    hover:        :default,
    pressed:      :blue,
    input_bg:     :black,
    bar_bg:       :black,
    success_fg:   :bright_green,
    warning_fg:   :bright_yellow,
    error_fg:     :bright_red,
    info_fg:      :bright_cyan,
    muted_fg:     :bright_black,
    disabled_fg:  :bright_black
  }
)
