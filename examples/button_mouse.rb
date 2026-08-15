# frozen_string_literal: true

# Usage: bundle exec ruby examples/button_mouse.rb
#
# Demonstrates Thaum::Button's mouse states. Move the cursor over a button to
# see it highlight, hold the left button to see the pressed color, and release
# over it to fire. Press-and-drag-away deliberately does *not* fire.
#
# Tab still cycles focus and Enter/Space still activates — mouse and keyboard
# share one activation path.
#
# The third button is disabled: it takes no focus and ignores the mouse.
#
# Press esc to quit.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

# Scrolling log of what has been pressed.
class PressLog
  include Thaum::Sigil

  rerenders_on :entries

  def initialize = @entries = []

  def focusable? = false

  def record(label) = self.entries = ([label] + @entries).first(6)

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bg)
    canvas.text(x: 0, y: 0, content: " pressed:", fg: theme.dim, bg: theme.bg)
    @entries.each_with_index do |label, i|
      canvas.text(x: 1, y: i + 1, content: "· #{label}", fg: theme.fg, bg: theme.bg)
    end
  end
end

class ButtonMouseApp
  include Thaum::App

  attr_reader :log

  def initialize
    @save    = Thaum::Button.new(label: "Save")
    @cancel  = Thaum::Button.new(label: "Cancel")
    @locked  = Thaum::Button.new(label: "Locked", disabled: true)
    @log     = PressLog.new
    @hint    = Thaum::Text.new(content: " click or Tab+Enter · esc quits")
  end

  def theme = Thaum::Themes::CATPPUCCIN_MOCHA

  def initial_focus = @save

  def on_key(event)
    quit if event.key == :escape
  end

  def on_event(event)
    return super unless event.is_a?(Thaum::Button::PressedEvent)

    @log.record(event.label)
  end

  def partition
    vertical do
      region(height: 1) { button_row }
      region(height: :fill) { @log }
      region(height: 1) { @hint }
    end
  end

  private

  def button_row
    horizontal do
      region(width: 10) { @save }
      region(width: 10) { @cancel }
      region(width: 10) { @locked }
      region(width: :fill) { @spacer ||= Thaum::Text.new(content: "") }
    end
  end
end

ButtonMouseApp.run if __FILE__ == $PROGRAM_NAME
