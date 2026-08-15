# frozen_string_literal: true

# Usage: bundle exec ruby examples/scheduler.rb
#
# Demonstrates the scheduler:
#
#   Countdown — one `every` timer that cancels itself from inside its own
#               callback when it reaches zero
#   Blinker   — an `every` timer cancelled from outside, by pressing `c`
#   App       — an `after` one-shot plus an `every` clock
#
# Press esc to quit.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

# Ticks down once a second on a single timer. One timer owns the whole
# countdown — splitting "count down" and "announce zero" across an `every`
# and an `after` would let the two drift apart under ragged tick deltas.
class Countdown
  include Thaum::Sigil

  rerenders_on :remaining, :done

  def initialize(from: 5)
    @remaining = from
    @done      = false
  end

  def focusable? = false

  def on_mount
    @timer = every(1.0) do
      self.remaining = remaining - 1
      next unless remaining.zero?

      self.done = true
      @timer.cancel
    end
  end

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bg)
    text = @done ? "liftoff" : "T-minus #{@remaining}"
    canvas.text(content: " #{text}", fg: @done ? theme.accent : theme.fg, bg: theme.bg)
  end
end

# A caret that toggles twice a second. Holds its Timer so something else can
# cancel it.
class Blinker
  include Thaum::Sigil

  rerenders_on :lit

  def initialize
    @lit = true
  end

  def focusable? = false

  def on_mount
    @timer = every(0.5) { self.lit = !lit }
  end

  def stop
    @timer&.cancel
    self.lit = true
  end

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bg)
    canvas.text(content: @lit ? " █ blinking" : "   blinking", fg: theme.accent, bg: theme.bg)
  end
end

class SchedulerApp
  include Thaum::App

  def initialize
    @countdown = Countdown.new(from: 5)
    @blinker   = Blinker.new
    @status    = Thaum::Text.new(content: " status: arming")
    @clock     = Thaum::Text.new(content: " elapsed 0s")
    @hint      = Thaum::Text.new(content: " c cancels the blink · esc quits")
    @elapsed   = 0
  end

  def theme = Thaum::Themes::CATPPUCCIN_MOCHA

  # App-level timers — same API as on a Sigil. `after` fires once and
  # retires; `every` keeps running until the app quits.
  def on_mount
    after(2.0) { @status.content = " status: armed" }
    every(1.0) do
      @elapsed += 1
      @clock.content = " elapsed #{@elapsed}s"
    end
  end

  def on_key(event)
    case event.key
    when :escape then quit
    when "c"     then @blinker.stop
    end
  end

  def partition
    vertical do
      region(height: 1)     { @countdown }
      region(height: 1)     { @blinker }
      region(height: 1)     { @status }
      region(height: 1)     { @clock }
      region(height: :fill) { @hint }
    end
  end
end

SchedulerApp.run if __FILE__ == $PROGRAM_NAME
