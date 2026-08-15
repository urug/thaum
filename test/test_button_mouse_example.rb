# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/button_mouse"

# Drives the shipped example through the harness so it can't rot.
class TestButtonMouseExample < Minitest::Test
  def harness(&) = Thaum::Test::Harness.run(ButtonMouseApp.new, cols: 40, rows: 8, &)

  def test_clicking_save_logs_it
    harness do |h|
      h.mouse(action: :press, button: :left, x: 4, y: 0)
      h.mouse(action: :release, button: :left, x: 4, y: 0)

      assert_includes h.text, "· Save"
    end
  end

  def test_clicking_cancel_logs_it
    harness do |h|
      h.mouse(action: :press, button: :left, x: 14, y: 0)
      h.mouse(action: :release, button: :left, x: 14, y: 0)

      assert_includes h.text, "· Cancel"
    end
  end

  def test_disabled_button_ignores_clicks
    harness do |h|
      h.mouse(action: :press, button: :left, x: 24, y: 0)
      h.mouse(action: :release, button: :left, x: 24, y: 0)

      refute_includes h.text, "· Locked"
    end
  end

  def test_press_on_one_button_and_release_on_another_activates_neither
    harness do |h|
      h.mouse(action: :press, button: :left, x: 4, y: 0)    # press Save
      h.mouse(action: :release, button: :left, x: 14, y: 0) # release over Cancel

      refute_includes h.text, "· Save"
      refute_includes h.text, "· Cancel"
    end
  end

  def test_keyboard_activation_still_works
    harness do |h|
      h.key(:enter)

      assert_includes h.text, "· Save", "initial_focus is Save"
    end
  end
end
