# frozen_string_literal: true

# Usage: bundle exec ruby examples/overlay.rb
#
# Press "d" to ask before deleting. In the dialog, "y" or Enter on [ Yes ]
# concludes it, "n", Escape or a click outside it dismisses it. Press "d"
# in the dialog to ask again on top of it. Outside the dialog, q quits.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

class Background
  include Thaum::Sigil

  def focusable? = false

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bg)
    canvas.text(content: "Press d to delete, q to quit.", fg: theme.fg, align: :center, y: canvas.height / 2)
  end
end

class Prompt
  include Thaum::Sigil

  def initialize(question) = (@question = question)
  def focusable? = false

  def render(canvas:, theme:)
    canvas.text(content: @question, fg: theme.warning_fg, align: :center, y: 0)
    canvas.text(content: "[y]es  [n]o  Esc cancels", fg: theme.muted_fg, align: :center, y: 1)
  end
end

# The dialog: its content in a box in the middle of the screen, with a
# backdrop around it that dismisses the dialog when clicked.
class ConfirmOverlay
  include Thaum::Overlay

  def initialize(question)
    @prompt = Prompt.new(question)
    @yes    = Thaum::Button.new(label: "Yes")
    @no     = Thaum::Button.new(label: "No")
    @box    = Thaum::Panel.new(child: Body.new(@prompt, @yes, @no), title: "Confirm")
  end

  def partition
    centered(width: 36, height: 7, press: :dismiss, style: :dim) { @box }
  end

  def on_event(event)
    case event
    when Thaum::Button::PressedEvent then conclude(event.label == "Yes")
    else super
    end
  end

  # Keys the dialog's Sigils leave stop here. Call super for the rest, so
  # a plain Escape still dismisses the dialog.
  def on_key(event)
    case event.key
    when "y" then conclude(true)
    when "n" then conclude(false)
    when "d" then summon(ConfirmOverlay.new("Really sure?")) { |on| on.conclude { |yes| conclude(yes) } }
    else super
    end
  end

  class Body
    include Thaum::Octagram

    def initialize(prompt, yes, no)
      @prompt = prompt
      @yes    = yes
      @no     = no
    end

    def partition
      vertical do
        region(height: 3) { @prompt }
        region(height: 1) do
          horizontal do
            region(width: :fill) { nil }
            region(width: 7) { @yes }
            region(width: 2) { nil }
            region(width: 6) { @no }
            region(width: :fill) { nil }
          end
        end
      end
    end
  end
end

class OverlayApp
  include Thaum::App

  def initialize
    @status     = Thaum::Text.new(content: "Nothing deleted yet.", align: :center)
    @background = Background.new
  end

  def partition
    vertical do
      region(height: 1) { @status }
      region(height: :fill) { @background }
    end
  end

  def on_key(event)
    case event.key
    when "q" then quit
    when "d" then ask
    end
  end

  private

  def ask
    summon(ConfirmOverlay.new("Delete everything?")) do |on|
      on.conclude { |yes| @status.content = yes ? "Deleted." : "Kept." }
      on.dismiss  { @status.content = "Cancelled." }
    end
  end
end

OverlayApp.run if $PROGRAM_NAME == __FILE__
