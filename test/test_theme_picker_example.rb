# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/theme_picker"

# Drives the shipped example through the harness so it can't rot.
class TestThemePickerExample < Minitest::Test
  def harness(&) = Thaum::Test::Harness.run(ThemePickerApp.new, cols: 70, rows: 12, &)

  # The list has more themes than rows, so it has to scroll to reach them.
  def test_the_last_theme_is_reachable_and_on_screen
    harness do |h|
      (Thaum::Themes.names.size - 1).times { h.key(:down) }

      assert_equal Thaum::Themes[Thaum::Themes.names.last], h.app.theme
      assert_includes h.text, Thaum::Themes.names.last.to_s
    end
  end

  def test_typing_filters_the_list_and_previews_the_match
    harness do |h|
      h.type("dracula")

      assert_equal Thaum::Themes[:dracula], h.app.theme
      refute_includes h.text, "nord"
    end
  end

  # With no match there is no theme under the cursor, so the preview keeps
  # the last one rather than failing.
  def test_no_match_keeps_the_last_theme
    harness do |h|
      h.type("dracula")
      h.type("zzz")

      assert_equal Thaum::Themes[:dracula], h.app.theme
    end
  end

  def test_every_name_fits_the_list_column
    longest = Thaum::Themes.names.max_by(&:length)

    harness do |h|
      h.type(longest.to_s)

      # The query line repeats the name after "/", so look for the list row.
      assert(h.text.lines.any? { |line| line.start_with?("#{longest} ") }, "#{longest} is cut off")
    end
  end
end
