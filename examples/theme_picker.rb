# frozen_string_literal: true

# Usage: bundle exec ruby examples/theme_picker.rb
#
# The App's theme is whatever the list cursor is on. Thaum resolves
# app.theme fresh each frame, so a cursor move reflects instantly in
# the preview pane — no events, no context, no on_update. Type to narrow
# the list; Escape clears what you typed, then quits.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

class PreviewSigil
  include Thaum::Sigil

  def focusable? = false

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bg)
    Thaum::Theme.tokens.each_with_index do |token, i|
      row = canvas.row(i + 1) or break

      color = theme.public_send(token)
      row.fill(bg: color, x: 2, width: 6)
      row.text(content: "#{token.to_s.ljust(14)} #{color.inspect.delete('"')}", fg: theme.fg, x: 10)
    end
  end
end

class ThemePickerApp
  include Thaum::App

  key_mapping escape: :quit
  event_mapping Thaum::Select::SelectedEvent => :ignore_event

  LIST_WIDTH = Thaum::Themes.names.map(&:length).max + 4

  def initialize
    @list    = Thaum::Select.new(items: Thaum::Themes.names.map(&:to_s), filter: true)
    @preview = PreviewSigil.new
    @shown   = Thaum::Themes.names.first
  end

  # While the filter matches nothing there's no theme under the cursor, so
  # the last one shown stays.
  def theme
    @shown = @list.current&.to_sym || @shown
    Thaum::Themes[@shown]
  end

  def partition
    horizontal do
      region(width: LIST_WIDTH) { @list }
      region(width: :fill) { @preview }
    end
  end
end

ThemePickerApp.run if __FILE__ == $PROGRAM_NAME
