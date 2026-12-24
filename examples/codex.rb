# frozen_string_literal: true

# Usage: bundle exec ruby examples/codex.rb
#
# Demonstrates Thaum::Codex: named pages in one region, with chrome (a title
# and a status line) that stays mounted while the pages swap.
#
#   c       on the order page: turn to the customer picker
#   ↑/↓ ⏎   in the picker: choose a customer; the picker emits a
#           CustomerPicked event and goes back, and the Shop puts the name
#           on the order
#   h / o   help / order page
#   esc     back (quits when there is nowhere to go back to)

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

CUSTOMERS = %w[Alice Bob Carol Dave Erin].freeze

# An ordinary app event: a page says what happened, and whoever is above it
# decides what that means.
CustomerPicked = Thaum::Event.define(:name)

# Knows nothing about the Codex it sits in: it asks for the picker by name.
class OrderPage
  include Thaum::Sigil
  include Thaum::Codex::Navigation

  key_mapping "c" => :choose_customer

  attr_reader :customer

  def customer=(name)
    @customer = name
    request_redraw
  end

  def render(canvas:, theme:)
    canvas.text(content: "Order", y: 0, fg: theme.accent)
    canvas.text(content: "Customer: #{@customer || '(none)'}", y: 2, fg: theme.fg)
    canvas.text(content: "press c to choose a customer", y: 4, fg: theme.dim)
  end

  private

  def choose_customer = turn_to(page: :customers)
end

# A reusable picker: it reports the pick and goes back to wherever the user
# came from, without knowing who wanted a customer.
class CustomerPicker
  include Thaum::Octagram
  include Thaum::Codex::Navigation

  event_mapping Thaum::Select::SelectedEvent => :picked

  attr_reader :list

  def initialize = @list = Thaum::Select.new(items: CUSTOMERS)

  def partition = vertical { region(height: :fill) { @list } }

  private

  def picked(event)
    emit(CustomerPicked.new(name: event.item))
    back
  end
end

class Shop
  include Thaum::Codex

  # Events from the pages arrive here, the picker's pick among them.
  event_mapping CustomerPicked => :customer_picked

  page(:order) { @order }
  pages customers: CustomerPicker
  page(:help) { Thaum::Text.new(content: "c choose · h help · o order · esc back", wrap: :word) }

  attr_reader :status

  def initialize
    @title  = Thaum::Text.new(content: " Order")
    @status = Thaum::Text.new(content: "")
    @order  = OrderPage.new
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

  private

  def customer_picked(event) = @order.customer = event.name
end

class CodexApp
  include Thaum::App

  key_mapping "h"     => :show_help,
              "o"     => :show_order,
              escape: :go_back

  # The Shop's on_turned already updated the chrome: nothing to do;
  # acknowledging it silences the unhandled-event warning.
  event_mapping Thaum::Codex::TurnedEvent => :ignore_event

  attr_reader :shop

  def initialize = @shop = Shop.new

  def partition = vertical { region(height: :fill) { @shop } }

  private

  def show_help = @shop.turn_to(page: :help)
  def show_order = @shop.turn_to(page: :order)
  def go_back = @shop.back || quit
end

CodexApp.run if __FILE__ == $PROGRAM_NAME
