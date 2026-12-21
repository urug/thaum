# frozen_string_literal: true

# Usage: bundle exec ruby examples/text_area.rb
#
# Demonstrates Thaum::TextArea — a multi-line editable field.
# Type to insert, Enter starts a new line, arrows/home/end/page up/down
# move (up and down remember the column), ctrl-home/end jump to the ends.
# Paste keeps its line breaks. Click to place the cursor. The wheel
# scrolls the view; the next key scrolls back to the cursor.
# Ctrl-W cycles soft wrap (none, char, word), shown in the status line.
# Ctrl/Alt-left/right move by word. Shift with a movement key, or a mouse
# drag, selects; Ctrl-A selects all and a double-click selects a word.
# Alt-C or Ctrl-Insert copies the selection and Ctrl-X or Shift-Delete cuts
# it: TextArea emits CopiedEvent, and this app sends the text to the system
# clipboard with copy_to_clipboard (OSC 52; tmux needs `set -g
# set-clipboard on`) and shows what was copied.
# Ctrl-_ (also sent for Ctrl-/ on most terminals) undoes and Ctrl-Y redoes:
# a run of typing or deleting is one step, and a paste, a cut or a line
# break is one step each. Ctrl-Z can't undo: Thaum keeps it for suspend.
# The status line shows whether there is anything to undo or redo.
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
    canvas.text(content: " ctrl-s submit  ctrl-_ undo  ctrl-y redo  ctrl-a all  alt-c copy  ctrl-x cut  " \
                         "ctrl-w wrap  esc quits",
                fg: theme.info_fg)
  end
end

class TextAreaApp
  include Thaum::App

  attr_reader :submitted, :copied

  def initialize
    @area      = Thaum::TextArea.new
    @message   = "(nothing submitted yet)"
    @status    = Thaum::Text.new(content: -> { " wrap: #{@area.wrap}   #{@message}   #{undo_state}" })
    @hint      = NoteHint.new
    @submitted = []
  end

  def on_mount
    focus(@area)
  end

  WRAP_CYCLE = Thaum::TextArea::WRAP_MODES

  # Ctrl-W bubbles out of the TextArea, like any Ctrl+character.
  def on_key(event)
    return quit if event.key == :escape
    return unless event.key == "w" && event.ctrl?

    @area.wrap = WRAP_CYCLE[(WRAP_CYCLE.index(@area.wrap) + 1) % WRAP_CYCLE.length]
  end

  def on_event(event)
    case event
    when Thaum::TextArea::SubmittedEvent then save(event.value)
    when Thaum::TextArea::CopiedEvent    then show_copied(event.text)
    end
  end

  def partition
    vertical do
      region(height: 1)     { @status }
      region(height: :fill) { @area }
      region(height: 1)     { @hint }
    end
  end

  private

  def save(value)
    @submitted << value
    lines = value.count("\n") + 1
    @message = "Saved note #{@submitted.length} (#{lines} #{lines == 1 ? 'line' : 'lines'})"
    @area.clear
  end

  def undo_state = "undo: #{@area.can_undo? ? 'yes' : 'no'}  redo: #{@area.can_redo? ? 'yes' : 'no'}"

  def show_copied(text)
    copy_to_clipboard(text)
    @copied = text
    @message = "Copied #{text.grapheme_clusters.length} characters"
  end
end

TextAreaApp.run if __FILE__ == $PROGRAM_NAME
