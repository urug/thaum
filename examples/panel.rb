# frozen_string_literal: true

# Usage: bundle exec ruby examples/panel.rb
#
# Demonstrates Thaum::Panel — a stock Octagram that draws a titled border
# around one child. Four Panels tile the screen as a grid:
#
#   ┌ Languages ──────┬ Options ─┐
#   │                 │          │
#   ├ Detail ─────────┼ Keys ────┤
#   │                 │          │
#   └─────────────────┴──────────┘
#
# Layout regions never overlap, so neighbors opt in to sharing an edge:
# the left Panel passes join: :right and the right one join: :left; the
# upper Panel passes join: :bottom and the lower one join: :top. The
# shared lines meet in ┬ ├ ┼ ┤ ┴, mid-edge too when they don't line up.
#
# Each Panel is a focus group: one Tab stop. Tab moves focus between the
# Languages and Options Panels, and lands back on the checkbox you left;
# ↑/↓ move inside a Panel, between Wrap and Numbers in Options. The Panel
# holding the focused Sigil draws its border in the theme's accent color.
# ↑/↓ and Enter pick a language, which retitles the Detail Panel.
# Press esc to quit.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

LANGUAGE_NOTES = {
  "Ruby"   => "Optimized for programmer happiness.",
  "Python" => "Batteries included.",
  "Elixir" => "Functional, on the BEAM.",
  "Rust"   => "Safety without a GC."
}.freeze

class PanelApp
  include Thaum::App

  key_mapping escape: :quit

  event_mapping Thaum::Select::SelectedEvent => :show_detail,
                # The checkboxes are read at render time: nothing to do;
                # acknowledging a change silences the unhandled-event warning.
                Thaum::Checkbox::ChangedEvent => :ignore_event

  attr_reader :languages, :wrap, :numbers, :detail

  def initialize
    @languages = Thaum::Select.new(items: LANGUAGE_NOTES.keys)
    @wrap      = Thaum::Checkbox.new(label: "Wrap", checked: true)
    @numbers   = Thaum::Checkbox.new(label: "Numbers")
    @note      = Thaum::Text.new(content: "Pick a language.", wrap: :word)
    @keys      = Thaum::Text.new(content: "tab: panel\n↑/↓: in panel\nenter: pick\nesc: quit", wrap: :word)
    @detail    = Thaum::Panel.new(child: @note, title: "Detail", join: %i[top right], padding: 1)
  end

  def partition
    vertical do
      region(height: :fill) do
        horizontal do
          region(width: :fill) { list_panel }
          region(width: 16)    { options_panel }
        end
      end
      region(height: 6) do
        horizontal do
          region(width: :fill) { @detail }
          region(width: 16)    { keys_panel }
        end
      end
    end
  end

  private

  def show_detail(event)
    @detail.title = event.item
    @note.content = LANGUAGE_NOTES.fetch(event.item)
  end

  def list_panel
    @list_panel ||= Thaum::Panel.new(child: @languages, title: "Languages", join: %i[right bottom])
  end

  def options_panel
    @options_panel ||= Thaum::Panel.new(child: Options.new(@wrap, @numbers), title: "Options", join: %i[left bottom])
  end

  def keys_panel
    @keys_panel ||= Thaum::Panel.new(child: @keys, title: "Keys", join: %i[top left])
  end

  # Panel wraps one child, so an Octagram packages the two checkboxes.
  class Options
    include Thaum::Octagram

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
