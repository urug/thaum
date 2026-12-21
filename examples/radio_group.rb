# frozen_string_literal: true

# Usage: bundle exec ruby examples/radio_group.rb
#
# Demonstrates Thaum::RadioGroup. Two groups in Panels: Tab moves between
# them, up/down move the cursor, Space or Enter (or a click) chooses. Size
# starts unanswered; Crust starts with a default. The status line reads each
# group's `value`, the way a form would. Press esc to quit.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

class OrderStatus
  include Thaum::Sigil

  def initialize(size:, crust:)
    @size  = size
    @crust = crust
  end

  def focusable? = false

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bar_bg)
    canvas.text(content: " size: #{@size.value || '(none)'}   crust: #{@crust.value || '(none)'}", fg: theme.fg)
  end
end

class Hint
  include Thaum::Sigil

  def focusable? = false

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bar_bg)
    canvas.text(content: " tab next   ↑/↓ move   space/enter/click choose   esc quits", fg: theme.dim)
  end
end

class RadioGroupApp
  include Thaum::App

  def initialize
    @size   = Thaum::RadioGroup.new(items: %w[small medium large family])
    @crust  = Thaum::RadioGroup.new(items: %w[thin regular deep-dish stuffed], chosen: 1)
    @panels = [Thaum::Panel.new(child: @size, title: "Size", join: %i[right]),
               Thaum::Panel.new(child: @crust, title: "Crust", join: %i[left])]
    @status = OrderStatus.new(size: @size, crust: @crust)
    @hint   = Hint.new
  end

  def on_key(event)
    quit if event.key == :escape
  end

  # The status line reads each group's value when it draws, so a change
  # only needs acknowledging.
  def on_event(event)
    return if event.is_a?(Thaum::RadioGroup::ChangedEvent)

    super
  end

  def partition
    vertical do
      region(height: 6) do
        horizontal do
          region(width: 20) { @panels[0] }
          region(width: 20) { @panels[1] }
          region(width: :fill) { nil }
        end
      end
      region(height: :fill) { nil }
      region(height: 1) { @status }
      region(height: 1) { @hint }
    end
  end
end

RadioGroupApp.run if __FILE__ == $PROGRAM_NAME
