# frozen_string_literal: true

# Usage: bundle exec ruby examples/panel.rb
#
# Demonstrates Thaum::Panel — a stock Octagram that draws a titled border
# around one child. Three Panels tile the screen:
#
#   ┌ Languages ─┬ Options ─┐
#   │            │          │
#   ├────────────┴──────────┤
#   │ detail               │
#   └──────────────────────┘
#
# Layout regions never overlap, so the right and bottom Panels pass
# join: :left / join: :top to draw that edge on their neighbor's border,
# where the box-drawing glyphs merge into ┬ ├ ┴ ┤.
#
# Tab moves focus between the list and the checkboxes; the Panel holding
# the focused Sigil draws its border in the theme's accent color.
# ↑/↓ and Enter pick a language, which retitles the bottom Panel.
# Press esc to quit.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

LANGUAGE_NOTES = {
  "Ruby"   => "A dynamic language with a focus on simplicity and productivity.",
  "Python" => "Batteries included; readability counts.",
  "Elixir" => "Functional, concurrent, and runs on the BEAM.",
  "Rust"   => "Memory safety without a garbage collector."
}.freeze

class PanelApp
  include Thaum::App

  attr_reader :languages, :wrap, :detail

  def initialize
    @languages = Thaum::Select.new(items: LANGUAGE_NOTES.keys)
    @wrap      = Thaum::Checkbox.new(label: "Wrap", checked: true)
    @numbers   = Thaum::Checkbox.new(label: "Numbers")
    @note      = Thaum::Text.new(content: "Pick a language with ↑/↓ and Enter. Tab switches panels.", wrap: :word)
    @detail    = Thaum::Panel.new(child: @note, title: "Detail", join: :top, padding: 1)
  end

  def on_key(event)
    quit if event.key == :escape
  end

  def on_event(event)
    return unless event.is_a?(Thaum::Select::SelectedEvent)

    @detail.title = event.item
    @note.content = LANGUAGE_NOTES.fetch(event.item)
  end

  def partition
    vertical do
      region(height: :fill) do
        horizontal do
          region(width: :fill) { @list_panel ||= Thaum::Panel.new(child: @languages, title: "Languages") }
          region(width: 16)    { @options_panel ||= Thaum::Panel.new(child: options, title: "Options", join: :left) }
        end
      end
      region(height: 6) { @detail }
    end
  end

  private

  def options
    @options ||= Options.new(@wrap, @numbers)
  end

  # A plain Layout: Panel wraps one child, so two checkboxes go in a Layout.
  class Options
    include Thaum::Layout

    def initialize(*boxes)
      @boxes = boxes
    end

    def partition
      vertical do
        @boxes.each { |box| region(height: 1) { box } }
        region(height: :fill) { @spacer ||= Thaum::Text.new(content: "") }
      end
    end
  end
end

PanelApp.run if __FILE__ == $PROGRAM_NAME
