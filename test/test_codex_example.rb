# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/codex"

# Drives the shipped example through the harness so it can't rot.
class TestCodexExample < Minitest::Test
  def harness(&) = Thaum::Test::Harness.run(CodexApp.new, cols: 60, rows: 10, &)

  def test_consulting_the_picker_brings_the_choice_back_to_the_order
    harness do |h|
      h.key("c")

      assert_includes h.text, "Customers"
      assert_instance_of Thaum::Select, h.focused
      h.key(:down)
      h.key(:enter)

      assert_includes h.text, "Customer: Bob"
      assert_equal :order, h.app.shop.current_page_name
      assert_instance_of OrderPage, h.focused
    end
  end

  def test_escape_from_the_picker_cancels_and_goes_back
    harness do |h|
      h.key("c")
      h.key(:escape)

      assert_includes h.text, "Customer: (none)"
      refute_predicate h.app.shop, :consulting?
    end
  end

  def test_picking_while_browsing_reaches_the_app
    harness do |h|
      h.key("p")
      h.key(:enter)

      assert_includes h.text, "Alice (just browsing)"
      assert_equal :customers, h.app.shop.current_page_name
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
