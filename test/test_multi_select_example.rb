# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/multi_select"

# Drives the shipped example through the harness so it can't rot.
class TestMultiSelectExample < Minitest::Test
  def harness(&) = Thaum::Test::Harness.run(MultiSelectApp.new, cols: 70, rows: 14, &)

  def status(h) = h.text.lines[-2]

  def test_starts_with_basil_checked
    harness do |h|
      assert_includes status(h), "1 picked: basil"
      assert_includes h.text, "[X] basil"
    end
  end

  def test_space_toggles_and_the_status_shows_the_emitted_set
    harness do |h|
      h.key(" ")
      assert_includes status(h), "2 picked: anchovies, basil"

      h.key(" ")
      assert_includes status(h), "1 picked: basil"
    end
  end

  def test_end_scrolls_to_the_last_topping
    harness do |h|
      h.key(:end)
      h.key(" ")

      assert_includes h.text, "[X] tomato"
      refute_includes h.text, "anchovies"
    end
  end

  def test_a_click_in_the_scrolled_list_toggles_the_row_under_the_pointer
    harness do |h|
      h.key(:end)
      h.mouse(action: :press, button: :left, x: 6, y: 1)
      h.mouse(action: :release, button: :left, x: 6, y: 1)

      assert_includes status(h), "basil, onion"
      assert_match(/│\[X\] onion/, h.text.lines[1], "the clicked row stays where it was")
    end
  end

  def test_ctrl_a_checks_all_then_none
    harness do |h|
      h.key("a", ctrl: true)
      assert_includes status(h), "23 picked"

      h.key("a", ctrl: true)
      assert_includes status(h), "0 picked: nothing yet"
    end
  end
end
