# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# The Shop and CustomerPicker in docs/codex.md, evaluated as they are printed
# there. The pages and data the doc leaves to the reader (OrderPage,
# InvoicePage, CUSTOMERS) and an App to hold the Shop are defined around them.
class TestCodexDoc < Minitest::Test
  DOC = File.read(File.expand_path("../docs/codex.md", __dir__))

  def self.snippet(name) = DOC[/<!-- doc-test: #{name} -->\n```ruby\n(.*?)```/m, 1]

  SHOP   = snippet("codex-shop")
  PICKER = snippet("codex-picker")

  SCAFFOLD = <<~RUBY
    CUSTOMERS = %w[Ada Grace].freeze

    class OrderPage
      include Thaum::Sigil

      def render(canvas:, theme:) = canvas.text(content: "order form", fg: theme.fg)
    end

    class InvoicePage
      include Thaum::Sigil

      def initialize(db:) = @db = db
      def render(canvas:, theme:) = canvas.text(content: "invoice from \#{@db}", fg: theme.fg)
    end
  RUBY

  APP = <<~RUBY
    class ShopApp
      include Thaum::App

      event_mapping CustomerPicked => :record,
                    Thaum::Codex::TurnedEvent => :ignore_event

      attr_reader :shop, :picked

      def initialize = @shop = Shop.new(db: "orders.db")
      def partition  = vertical { region(height: :fill) { @shop } }

      private

      def record(event) = @picked = event.name
    end
  RUBY

  def setup
    refute_nil SHOP, "docs/codex.md codex-shop marker or code block moved"
    refute_nil PICKER, "docs/codex.md codex-picker marker or code block moved"
    @scope = Module.new
    @scope.module_eval(SCAFFOLD)
    @scope.module_eval(PICKER) # Shop's `pages` names CustomerPicker
    @scope.module_eval(SHOP)
    @scope.module_eval(APP)
  end

  def run_shop(&)
    Thaum::Test::Harness.run(@scope::ShopApp.new, cols: 30, rows: 6, &)
  end

  def test_starts_on_the_first_declared_page_inside_the_chrome
    run_shop do |h|
      assert_equal :order, h.app.shop.current_page_name
      assert_includes h.text, "order form"
      assert_includes h.text, "Order"
    end
  end

  def test_on_turned_retitles_the_chrome
    run_shop do |h|
      h.app.shop.turn_to(page: :customers)
      h.tick

      assert_includes h.text, "Customers"
      assert_includes h.text, "Ada"
    end
  end

  def test_block_page_is_built_on_the_codex_with_its_ivars
    run_shop do |h|
      h.app.shop.turn_to(page: :invoice)
      h.tick

      assert_includes h.text, "invoice from orders.db"
    end
  end

  def test_a_pick_reaches_the_app_and_the_picker_turns_back
    run_shop do |h|
      h.app.shop.turn_to(page: :customers)
      h.tick
      h.key(:down).key(:enter)

      assert_equal "Grace", h.app.picked
      assert_equal :order, h.app.shop.current_page_name
      assert_includes h.text, "Order"
    end
  end
end
