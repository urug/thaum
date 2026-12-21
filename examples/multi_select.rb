# frozen_string_literal: true

# Usage: bundle exec ruby examples/multi_select.rb
#
# Demonstrates Thaum::MultiSelect. Up/down move the cursor, Space or Enter
# (or a click) toggles the item under it, and Ctrl-A checks every item, or
# clears them all once they are. The list is taller than its Panel, so it
# scrolls. The status line shows the set each MultiSelect::ChangedEvent
# carries. Press esc to quit; the checked toppings are printed on exit.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

TOPPINGS = %w[
  anchovies artichoke bacon basil capers cheddar chicken chorizo eggplant
  feta garlic ham jalapeños mushrooms olives onion pepperoni pineapple
  ricotta rocket spinach sweetcorn tomato
].freeze

class Picked
  include Thaum::Sigil

  rerenders_on :items

  def initialize = @items = []

  def focusable? = false

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bar_bg)
    summary = @items.empty? ? "nothing yet" : @items.join(", ")
    canvas.text(content: " #{@items.length} picked: #{summary}", fg: theme.fg)
  end
end

class Hint
  include Thaum::Sigil

  def focusable? = false

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bar_bg)
    canvas.text(content: " ↑/↓ move   space/enter/click toggle   ctrl-a all/none   esc quits", fg: theme.dim)
  end
end

class MultiSelectApp
  include Thaum::App

  attr_reader :list

  def initialize
    @list   = Thaum::MultiSelect.new(items: TOPPINGS, checked: [TOPPINGS.index("basil")])
    @panel  = Thaum::Panel.new(child: @list, title: "Toppings")
    @picked = Picked.new
    @picked.items = @list.value
    @hint = Hint.new
  end

  def on_key(event)
    quit if event.key == :escape
  end

  def on_event(event)
    return super unless event.is_a?(Thaum::MultiSelect::ChangedEvent)

    @picked.items = event.items
  end

  def partition
    vertical do
      region(height: 10) do
        horizontal do
          region(width: 24) { @panel }
          region(width: :fill) { nil }
        end
      end
      region(height: :fill) { nil }
      region(height: 1) { @picked }
      region(height: 1) { @hint }
    end
  end
end

if __FILE__ == $PROGRAM_NAME
  app = MultiSelectApp.new
  Thaum.run(app)
  puts app.list.value.join(", ") unless app.list.value.empty?
end
