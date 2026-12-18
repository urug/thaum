# frozen_string_literal: true

# Usage: bundle exec ruby examples/text_area.rb
#
# Demonstrates Thaum::TextArea — a multi-line editable field.
# Type to insert, Enter starts a new line, arrows/home/end/page up/down
# move (up and down remember the column), ctrl-home/end jump to the ends.
# Paste keeps its line breaks. Click to place the cursor. The wheel
# scrolls the view; the next key scrolls back to the cursor.
# Ctrl-S (or Alt-Enter) submits: the app records the note and clears the
# field — TextArea itself never clears on submit.
# Press esc to quit.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

class NoteHint
  include Thaum::Sigil

  def focusable? = false

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bar_bg)
    canvas.text(content: " enter new line   ctrl-s / alt-enter submit   esc quits", fg: theme.info_fg)
  end
end

class TextAreaApp
  include Thaum::App

  attr_reader :submitted

  def initialize
    @status    = Thaum::Text.new(content: " (nothing submitted yet)")
    @area      = Thaum::TextArea.new
    @hint      = NoteHint.new
    @submitted = []
  end

  def on_mount
    focus(@area)
  end

  def on_key(event)
    quit if event.key == :escape
  end

  def on_event(event)
    return unless event.is_a?(Thaum::TextArea::SubmittedEvent)

    @submitted << event.value
    lines = event.value.count("\n") + 1
    @status.content = " Saved note #{@submitted.length} (#{lines} #{lines == 1 ? 'line' : 'lines'})"
    @area.clear
  end

  def partition
    vertical do
      region(height: 1)     { @status }
      region(height: :fill) { @area }
      region(height: 1)     { @hint }
    end
  end
end

TextAreaApp.run if __FILE__ == $PROGRAM_NAME
