# frozen_string_literal: true

# The terminal's own palette, for a light background; see ansi_dark. The
# normal colors, darker than the bright ones in most palettes, read
# better on a light background, and white (a light gray in most palettes)
# sets bars and inputs apart. After Textual's ansi-light.
Thaum::Themes.register(
  ansi_light: {
    bg:           :default,
    fg:           :default,
    accent:       :blue,
    border:       :bright_black,
    dim:          :bright_black,
    selection:    :default,
    selection_fg: :default,
    hover:        :default,
    pressed:      :bright_blue,
    input_bg:     :white,
    bar_bg:       :white,
    success_fg:   :green,
    warning_fg:   :yellow,
    error_fg:     :red,
    info_fg:      :cyan,
    muted_fg:     :bright_black,
    disabled_fg:  :bright_black
  }
)
