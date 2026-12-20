# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/radio_group"

# Drives the shipped example through the harness so it can't rot.
class TestRadioGroupExample < Minitest::Test
  def harness(&) = Thaum::Test::Harness.run(RadioGroupApp.new, cols: 60, rows: 10, &)

  def status(h) = h.text.lines[-2]

  def test_size_starts_unanswered_and_crust_has_a_default
    harness do |h|
      assert_includes status(h), "size: (none)   crust: regular"
      assert_includes h.text, "(•) regular"
    end
  end

  def test_keys_choose_a_size
    harness do |h|
      h.key(:down)
      h.key(" ")

      assert_includes status(h), "size: medium"
      assert_includes h.text, "(•) medium"
    end
  end

  def test_a_click_chooses_in_the_group_it_lands_in
    harness do |h|
      h.mouse(action: :press, button: :left, x: 24, y: 4) # Crust's fourth row
      h.mouse(action: :release, button: :left, x: 24, y: 4)

      assert_includes status(h), "crust: stuffed"
      assert_includes h.text, "( ) regular"
    end
  end

  def test_tab_moves_to_the_crust_group
    harness do |h|
      h.key(:tab)
      h.key(:up)
      h.key(:enter)

      assert_includes status(h), "size: (none)   crust: thin"
    end
  end
end
