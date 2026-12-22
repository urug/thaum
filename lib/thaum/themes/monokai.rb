# frozen_string_literal: true

# Monokai, by Wimer Hazenberg (no license stated in either source): colors from the
# TextMate Monokai.tmTheme, https://github.com/filmgirl/TextMate-Themes/blob/master/Monokai.tmTheme,
# plus black2 from Sublime Text 4's Monokai (Sublime HQ, Wimer Hazenberg),
# https://github.com/twolfson/sublime-files/blob/master/Packages/Color%20Scheme%20-%20Default/Monokai.sublime-color-scheme
Thaum::Themes.register(
  monokai: {
    bg:           "#272822",
    fg:           "#f8f8f2",
    accent:       "#66d9ef",
    border:       "#3e3d32",
    dim:          "#75715e",
    selection:    "#49483e",
    selection_fg: "#f8f8f2",
    pressed:      "#212117", # ST4 Monokai.sublime-color-scheme black2, hsl(60, 17%, 11%)
    input_bg:     "#212117",
    bar_bg:       "#212117",
    success_fg:   "#a6e22e",
    warning_fg:   "#e6db74",
    error_fg:     "#f92672",
    info_fg:      "#66d9ef",
    muted_fg:     "#75715e",
    disabled_fg:  "#75715e"
  }
)
