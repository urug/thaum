# frozen_string_literal: true

# Ayu Light, by Konstantin Pschera (MIT): https://github.com/ayu-theme/ayu-colors
Thaum::Themes.register(
  ayu_light: {
    bg:           "#fcfcfc",
    fg:           "#5c6166",
    accent:       "#e77316", # orange.l2: the accent tint #f29718 is 2.22:1 on bg; this is 2.98:1
    border:       "#eaedef", # ui.line #6b7d8f1f over bg
    dim:          "#adaeb1",
    selection:    "#d7e4f6", # editor.selection.active #035bd626 over bg
    selection_fg: "#5c6166",
    pressed:      "#f8f9fa",
    input_bg:     "#f8f9fa",
    bar_bg:       "#ebeef0",
    success_fg:   "#6cbf43",
    warning_fg:   "#eba400",
    error_fg:     "#e65050",
    info_fg:      "#4cbf99",
    muted_fg:     "#828e9f",
    disabled_fg:  "#adaeb1"
  }
)
