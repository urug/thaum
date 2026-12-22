# frozen_string_literal: true

# Usage: bundle exec ruby examples/theme_picker.rb
#
# The App's theme is whatever the list cursor is on. Thaum resolves
# app.theme fresh each frame, so a cursor move reflects instantly in
# the preview pane — no events, no context, no on_update.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

SLOTS = %i[
  bg fg accent border
  success_fg warning_fg error_fg info_fg
  dim muted_fg disabled_fg
  selection selection_fg pressed
  input_bg bar_bg
].freeze

class ThemeList
  include Thaum::Sigil

  key_mapping up:   :move_up,
              down: :move_down

  def initialize
    @themes = Thaum::Themes.names
    @cursor = 0
  end

  def current = @themes.fetch(@cursor)

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bar_bg)
    @themes.each_with_index do |item, i|
      row = canvas.row(i) or break

      selected = i == @cursor
      bg = selected ? theme.selection : theme.bar_bg
      fg = selected ? theme.accent    : theme.fg
      row.fill(fg: fg, bg: bg, highlight: selected)
      row.text(content: " #{item}", fg: fg, bg: bg)
    end
  end

  def move_up = move(-1)
  def move_down = move(1)

  def move(offset)
    @cursor = (@cursor + offset) % @themes.size
  end
end

class PreviewSigil
  include Thaum::Sigil

  def focusable? = false

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bg)
    SLOTS.each_with_index do |slot, i|
      row = canvas.row(i + 1) or break

      color = theme.public_send(slot)
      row.fill(bg: color, x: 2, width: 6)
      row.text(content: "#{slot.to_s.ljust(14)} #{color}", fg: theme.fg, x: 10)
    end
  end
end

class ThemePickerApp
  include Thaum::App

  key_mapping escape: :quit

  def initialize
    @list    = ThemeList.new
    @preview = PreviewSigil.new
  end

  def theme = Thaum::Themes[@list.current]

  def partition
    horizontal do
      region(width: 22) { @list }
      region(width: :fill) { @preview }
    end
  end
end

ThemePickerApp.run
