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

  def test_paste_inserts_at_cursor_with_line_breaks_as_spaces
    Thaum::Test::Harness.run(TextInputApp.new, cols: 60, rows: 5) do |h|
      h.type("[]").key(:left).paste("one\ntwo").key(:enter)

      assert_equal ["[one two]"], h.app.submitted
    end
  end

  def test_non_ascii_typing
    Thaum::Test::Harness.run(TextInputApp.new, cols: 60, rows: 5) do |h|
      h.type("héllo 漢字").key(:enter)

      assert_includes h.text, "Hello, héllo 漢字!"
    end
  end

  def test_escape_quits
    Thaum::Test::Harness.run(TextInputApp.new, cols: 60, rows: 5) do |h|
      h.key(:escape)

      refute h.running?
    end
  end

  def test_name_shows_its_placeholder_until_typed_in
    Thaum::Test::Harness.run(TextInputApp.new, cols: 60, rows: 5) do |h|
      assert_includes h.text, "Name: Ada Lovelace"

      h.type("Bo")

      assert_includes h.text, "Name: Bo"
      refute_includes h.text, "Lovelace"
    end
  end

  def test_pin_is_masked_and_takes_only_digits
    Thaum::Test::Harness.run(TextInputApp.new, cols: 60, rows: 5) do |h|
      h.key(:tab).type("12a3")

      assert_equal "123", h.app.pin.value
      assert_includes h.text, "PIN:  ***"
      refute_includes h.text, "123"
    end
  end

  def test_pin_status_follows_each_edit
    Thaum::Test::Harness.run(TextInputApp.new, cols: 60, rows: 5) do |h|
      assert_includes h.text, "needs at least 4 digits"

      h.key(:tab).type("1234")

      assert_includes h.text, "PIN looks good"

      h.key(:backspace)

      assert_includes h.text, "needs at least 4 digits"
    end
  end

  def test_enter_on_the_pin_reports_whether_it_is_valid
    Thaum::Test::Harness.run(TextInputApp.new, cols: 60, rows: 5) do |h|
      h.key(:tab).type("12").key(:enter)

      assert_includes h.text, "PIN needs at least 4 digits"
      assert_empty h.app.submitted

      h.type("34").key(:enter)

      assert_includes h.text, "PIN accepted"
    end
  end
end
