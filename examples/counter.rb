# frozen_string_literal: true

# Usage: bundle exec ruby examples/counter.rb

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

class CounterSigil
  include Thaum::Sigil

  # Unmapped keys (escape) fall through to the default on_key, which
  # passes them up to the app.
  key_mapping up:   :increment,
              down: :decrement

  def initialize
    @count = 0
  end

  def increment = @count += 1
  def decrement = @count -= 1

  def render(canvas:, theme:)
    y = canvas.height / 2

    canvas.fill(bg: theme.bg)
    canvas.text(content: "Count: #{@count}", fg: theme.fg, align: :center, y: y)
    canvas.text(content: "↑ / ↓ to change  escape to quit", fg: theme.dim, align: :center, y: y + 2)
  end
end

class CounterApp
  include Thaum::App

  key_mapping escape: :quit

  def initialize
    @counter = CounterSigil.new
  end

  def partition
    vertical do
      region(height: :fill) { @counter }
    end
  end
end

CounterApp.run if __FILE__ == $PROGRAM_NAME
