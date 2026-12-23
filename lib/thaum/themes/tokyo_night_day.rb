# frozen_string_literal: true

# Tokyo Night, by Folke Lemaitre (Apache-2.0): https://github.com/folke/tokyonight.nvim
Thaum::Themes.register(
  tokyo_night_day: {
    bg:           "#e1e2e7",
    fg:           "#3760bf",
    accent:       "#2e7de9",
    border:       "#a8aecb",
    dim:          "#848cb5",
    selection:    "#b7c1e3",
    selection_fg: "#2d4f9d", # fg #3760bf darkened: 3.28:1 on selection, 4.33:1 here
    pressed:      "#d0d5e3",
    input_bg:     "#d0d5e3",
    bar_bg:       "#d0d5e3",
    bar_fg:       "#2d4f9d", # selection_fg: fg is 3.99:1 on bar_bg
    success_fg:   "#587539",
    warning_fg:   "#8c6c3e",
    error_fg:     "#f52a65",
    info_fg:      "#007197",
    muted_fg:     "#68709a",
    disabled_fg:  "#8990b3"
  }
)
