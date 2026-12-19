# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/codex"

# Drives the shipped example through the harness so it can't rot.
class TestCodexExample < Minitest::Test
  def harness(&) = Thaum::Test::Harness.run(CodexApp.new, cols: 60, rows: 10, &)

  def test_picking_a_customer_puts_the_name_on_the_order
    harness do |h|
      h.key("c")

      assert_includes h.text, "Customers"
      assert_instance_of Thaum::Select, h.focused
      h.key(:down)
      h.key(:enter)

      assert_includes h.text, "Customer: Bob"
      assert_equal :order, h.app.shop.current_page_name
      assert_empty h.app.shop.history
      assert_instance_of OrderPage, h.focused
    end
  end

  def test_escape_from_the_picker_goes_back_without_a_pick
    harness do |h|
      h.key("c")
      h.key(:escape)

      assert_includes h.text, "Customer: (none)"
      assert_equal :order, h.app.shop.current_page_name
    end
  end

  def test_escape_with_no_history_quits
    harness do |h|
      h.key("h")

      assert_includes h.text, "esc back"
      h.key(:escape)

      assert_predicate h, :running?
      h.key(:escape)

      refute_predicate h, :running?
    end
  end
end
