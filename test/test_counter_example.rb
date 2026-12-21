# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/counter"

# The counter maps bare Up/Down. A modifier-held arrow is a different chord.
class TestCounterExample < Minitest::Test
  def count(h) = h.app.instance_variable_get(:@counter).instance_variable_get(:@count)

  def test_up_and_down_change_the_count
    Thaum::Test::Harness.run(CounterApp.new, cols: 40, rows: 8) do |h|
      h.key(:up).key(:up).key(:down)

      assert_equal 1, count(h)
    end
  end

  def test_modified_arrows_do_not_change_the_count
    Thaum::Test::Harness.run(CounterApp.new, cols: 40, rows: 8) do |h|
      h.key(:up, ctrl: true).key(:down, alt: true).key(:up, shift: true)

      assert_equal 0, count(h)
    end
  end

  def test_escape_bubbles_to_the_app_and_quits
    Thaum::Test::Harness.run(CounterApp.new, cols: 40, rows: 8) do |h|
      h.key(:escape)

      refute_predicate h, :running?
    end
  end
end
