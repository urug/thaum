# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/theme_picker"

# Drives the shipped example through the harness so it can't rot.
class TestThemePickerExample < Minitest::Test
  def harness(&) = Thaum::Test::Harness.run(ThemePickerApp.new, cols: 110, rows: 34, &)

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
      assert(h.text.lines.any? { |line| line.start_with?("│#{longest} ") }, "#{longest} is cut off")
    end
  end

  # The preview is there to show the theme: its widgets draw in the colors
  # of whichever theme the list is on.
  def test_the_preview_draws_in_the_chosen_themes_colors
    harness do |h|
      h.type("dracula")
      dracula = Thaum::Themes[:dracula]

      assert_equal dracula.error_fg, fg_of(h, "Deploy failed")
      assert_equal dracula.success_fg, fg_of(h, "Build passed")
      assert_equal dracula.bar_bg, bg_of(h, "esc: quit")
    end
  end

  # ←/→ belong to the tab strip, which is horizontal: Tab from the theme
  # list reaches it, and there they switch pages.
  def test_arrows_on_the_tab_strip_switch_between_the_widgets_and_colors_pages
    harness do |h|
      h.type("dracula")

      assert_includes h.text, "Deploy failed"
      refute_includes h.text, Thaum::Themes[:dracula].bg

      h.key(:tab)
      h.key(:right)

      refute_includes h.text, "Deploy failed"
      Thaum::Theme.tokens.each { |token| assert_includes h.text, token.to_s }
      assert_includes h.text, Thaum::Themes[:dracula].bg, "the Colors page shows each token's value"

      h.key(:left)

      assert_includes h.text, "Deploy failed"
    end
  end

  # The theme list is vertical, so ←/→ there leave the page alone.
  def test_arrows_in_the_theme_list_do_not_switch_pages
    harness do |h|
      h.key(:right)

      assert_includes h.text, "Deploy failed"
      h.key(:left)

      assert_includes h.text, "Deploy failed"
    end
  end

  def test_the_colors_page_shows_every_token_on_an_80_by_24_terminal
    Thaum::Test::Harness.run(ThemePickerApp.new, cols: 80, rows: 24) do |h|
      h.key(:tab)
      h.key(:right)

      Thaum::Theme.tokens.each { |token| assert_includes h.text, "#{token} ", token }
    end
  end

  def test_the_status_bar_says_how_to_switch_pages
    harness { |h| assert_includes h.text, "←/→ on tabs: page" }
  end

  private

  def position_of(harness, text)
    harness.text.lines.each_with_index do |line, y|
      x = line.index(text) and return [x, y]
    end
    flunk "#{text.inspect} is not on screen"
  end

  def fg_of(harness, text) = style_at(harness, text).fg
  def bg_of(harness, text) = style_at(harness, text).bg

  def style_at(harness, text)
    x, y = position_of(harness, text)
    harness.buffer.cell(x: x, y: y).style
  end
end
