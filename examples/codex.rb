# frozen_string_literal: true

# Usage: bundle exec ruby examples/codex.rb
#
# Demonstrates Thaum::Codex: named pages in one region, with chrome (a title
# and a status line) that stays mounted while the pages swap.
#
#   c       on the order page: consult the customer picker; the picked name
#           comes back to the order page, which never names the picker
#   ↑/↓ ⏎   in the picker: choose a customer (answers the consult)
#   p       browse the picker directly; a pick there has no consult to end,
#           so its Answer bubbles up to the App
#   h / o   help / order page
#   esc     back (quits when there is nowhere to go back to)

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

CUSTOMERS = %w[Alice Bob Carol Dave Erin].freeze

# Knows nothing about the Codex it sits in: it asks for a customer with
# `consult` and gets the answer back in the block.
class OrderPage
  include Thaum::Sigil
  include Thaum::Codex::Navigation

  attr_reader :customer

  def on_key(event)
    return emit(event) unless event.key == "c"

    consult(page: :customers) do |name|
      @customer = name
      request_render
    end
  end

  def render(canvas:, theme:)
    canvas.text(content: "Order", y: 0, fg: theme.accent)
    canvas.text(content: "Customer: #{@customer || '(none)'}", y: 2, fg: theme.fg)
    canvas.text(content: "press c to choose a customer", y: 4, fg: theme.dim)
  end
end

# A reusable picker: answers whoever consulted it.
class CustomerPicker
  include Thaum::Octagram
  include Thaum::Codex::Navigation

  attr_reader :list

  def initialize = @list = Thaum::Select.new(items: CUSTOMERS)

  def partition = vertical { region(height: :fill) { @list } }

  def on_event(event)
    return emit(event) unless event.is_a?(Thaum::Select::SelectedEvent)

    answer(event.item)
  end
end

class Shop
  include Thaum::Codex

  pages order: OrderPage, customers: CustomerPicker
  page(:help) { Thaum::Text.new(content: "c choose · p browse · h help · o order · esc back", wrap: :word) }

  attr_reader :status

  def initialize
    @title  = Thaum::Text.new(content: " Order")
    @status = Thaum::Text.new(content: "")
  end

  def partition
    vertical do
      region(height: 1)     { @title }
      region(height: :fill) { current_page }
      region(height: 1)     { @status }
    end
  end

  def on_turned(from:, to:)
    @title.content  = " #{to.to_s.capitalize}"
    @status.content = " from #{from} · history #{history.join(' > ')}"
  end
end

class CodexApp
  include Thaum::App

  attr_reader :shop

  def initialize = @shop = Shop.new

  def partition = vertical { region(height: :fill) { @shop } }

  def on_key(event)
    case event.key
    when "p"     then @shop.turn_to(page: :customers)
    when "h"     then @shop.turn_to(page: :help)
    when "o"     then @shop.turn_to(page: :order)
    when :escape then @shop.back || quit
    end
  end

  def on_event(event)
    case event
    when Thaum::Codex::TurnedEvent then nil # the Shop's on_turned already updated the chrome
    when Thaum::Codex::Answer      then @shop.status.content = " #{event.value} (just browsing)"
    else super
    end
  end
end

CodexApp.run if __FILE__ == $PROGRAM_NAME
