# frozen_string_literal: true

# Usage: bundle exec ruby examples/text_input.rb
#
# Demonstrates Thaum::TextInput — a single-line editable field.
# Type to insert, ←/→/home/end move the cursor, backspace/delete edit.
# Tab moves between the two fields.
#
# Name shows a placeholder while it is empty and stops at 30 characters.
# Enter submits it: the value is echoed above and the field clears.
# Pasting inserts at the cursor (line breaks become spaces), and non-ASCII
# typing (é, 漢字) works.
#
# PIN is a password field: it draws * for each digit, ignores anything but
# digits, stops at 6, and is invalid (drawn in the error color) until it has
# at least 4. Every edit emits ChangedEvent, which keeps the status line
# beside it up to date.
# Press esc to quit.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

class Hint
  include Thaum::Sigil

  def focusable? = false

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bar_bg)
    canvas.text(content: " type, enter submits   tab next field   ←/→ home/end move   esc quits",
                fg: theme.info_fg)
  end
end

class TextInputApp
  include Thaum::App

  PIN_RULE = ->(pin) { "needs at least 4 digits" if pin.length < 4 }

  attr_reader :submitted, :pin

  def initialize
    @name      = Thaum::TextInput.new(placeholder: "Ada Lovelace", max_length: 30)
    @pin       = Thaum::TextInput.new(placeholder: "4 to 6 digits", mask: "*", accept: /\d/,
                                      max_length: 6, validate: PIN_RULE)
    @echo      = Thaum::Text.new(content: " (nothing submitted yet)")
    @pin_state = Thaum::Text.new(content: pin_status)
    @hint      = Hint.new
    @submitted = []
  end

  def on_mount
    focus(@name)
  end

  def on_key(event)
    quit if event.key == :escape
  end

  def on_event(event)
    case event
    when Thaum::TextInput::ChangedEvent   then @pin_state.content = pin_status
    when Thaum::TextInput::SubmittedEvent then submit(event)
    end
  end

  def partition
    vertical do
      region(height: 1) { @echo }
      region(height: 1) { field(" Name:", @name) }
      region(height: 1) { field(" PIN:", @pin, status: @pin_state) }
      region(height: :fill) { sigil(:spacer) { Thaum::Spacer.new } }
      region(height: 1)     { @hint }
    end
  end

  private

  def field(label, input, status: nil)
    horizontal do
      region(width: 7)     { sigil([:label, label]) { Thaum::Text.new(content: label) } }
      region(width: :fill) { input }
      region(width: 26)    { status } if status
    end
  end

  def pin_status = @pin.valid? ? " ✓ PIN looks good" : " ✗ #{@pin.error}"

  # The event doesn't say which field sent it, so ask the focused one.
  def submit(event)
    if focused_sigil.equal?(@pin)
      @echo.content = @pin.valid? ? " PIN accepted" : " PIN #{@pin.error}"
    else
      @submitted << event.value
      @echo.content = " Hello, #{event.value}!"
      @name.clear
    end
  end
end

TextInputApp.run if __FILE__ == $PROGRAM_NAME
