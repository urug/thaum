# frozen_string_literal: true

# Usage: bundle exec ruby examples/text_input.rb
#
# Demonstrates Thaum::TextInput — a single-line editable field.
# Type to insert, ←/→/home/end move the cursor, backspace/delete edit.
# Enter submits: the value is echoed above and the field clears.
# Pasting inserts at the cursor (line breaks become spaces), and non-ASCII
# typing (é, 漢字) works.
# Press esc to quit.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

class Hint
  include Thaum::Sigil

  def focusable? = false

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bar_bg)
    canvas.text(content: " type, enter submits   ←/→ home/end move   esc quits", fg: theme.info_fg)
  end
end

class TextInputApp
  include Thaum::App

  attr_reader :submitted

  def initialize
    @label     = Thaum::Text.new(content: " Name:")
    @input     = Thaum::TextInput.new
    @echo      = Thaum::Text.new(content: " (nothing submitted yet)")
    @hint      = Hint.new
    @submitted = []
  end

  def on_mount
    focus(@input)
  end

  def on_key(event)
    quit if event.key == :escape
  end

  def on_event(event)
    return unless event.is_a?(Thaum::TextInput::SubmittedEvent)

    @submitted << event.value
    @echo.content = " Hello, #{event.value}!"
    @input.clear
  end

  def partition
    vertical do
      region(height: 1) { @echo }
      region(height: 1) do
        horizontal do
          region(width: 7)     { @label }
          region(width: :fill) { @input }
        end
      end
      region(height: :fill) { @spacer ||= Thaum::Text.new(content: "") }
      region(height: 1)     { @hint }
    end
  end
end

TextInputApp.run if __FILE__ == $PROGRAM_NAME
