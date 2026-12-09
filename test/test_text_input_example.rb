# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/text_input"

# Drives the shipped example through the harness so it can't rot.
class TestTextInputExample < Minitest::Test
  def test_input_is_focused_on_mount
    Thaum::Test::Harness.run(TextInputApp.new, cols: 60, rows: 5) do |h|
      assert_kind_of Thaum::TextInput, h.focused
    end
  end

  def test_typing_shows_in_the_field
    Thaum::Test::Harness.run(TextInputApp.new, cols: 60, rows: 5) do |h|
      h.type("Ada")

      assert_includes h.text, "Name: Ada"
    end
  end

  def test_enter_echoes_and_clears
    Thaum::Test::Harness.run(TextInputApp.new, cols: 60, rows: 5) do |h|
      h.type("Ada").key(:enter)

      assert_equal ["Ada"], h.app.submitted
      assert_includes h.text, "Hello, Ada!"
      assert_equal "", h.focused.value
    end
  end

  def test_cursor_keys_edit_mid_string
    Thaum::Test::Harness.run(TextInputApp.new, cols: 60, rows: 5) do |h|
      h.type("Ad").key(:home).type("M").key(:end).type("a").key(:enter)

      assert_equal ["MAda"], h.app.submitted
    end
  end

  def test_escape_quits
    Thaum::Test::Harness.run(TextInputApp.new, cols: 60, rows: 5) do |h|
      h.key(:escape)

      refute h.running?
    end
  end
end
