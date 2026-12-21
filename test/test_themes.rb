# frozen_string_literal: true

require "test_helper"
require "support/terminal_palette"

class TestThemes < Minitest::Test
  include TerminalPalette

  # CONTRAST_RULES each built-in theme misses once its colors are reduced to
  # the tier's palette. Matched exactly, so a new miss fails the test and so
  # does an entry that no longer applies.
  CONTRAST_GAPS = {
    "256": {
      solarized_light: %i[fg/bg selection_fg/selection] # 3.87 < 4.0 and 4.13 < 4.3
    },
    ansi: {
      catppuccin_latte: %i[selection_fg/selection], # white on bright_black: 3.21 < 4.3
      gruvbox_dark:     %i[selection_fg/selection]  # white on bright_black: 3.21 < 4.3
    }
  }.freeze

  def test_default_theme_has_semantic_tokens
    t = Thaum::Themes::DEFAULT

    refute_nil t.success_fg
    refute_nil t.warning_fg
    refute_nil t.error_fg
    refute_nil t.info_fg
    refute_nil t.muted_fg
    refute_nil t.disabled_fg
  end

  def test_theme_new_back_compat_defaults_semantic_tokens
    t = Thaum::Theme.new(
      bg: "#000000",
      fg: "#ffffff",
      accent: "#00aaff",
      border: "#333333",
      dim: "#777777",
      selection: "#111111",
      selection_fg: "#ffffff",
      pressed: "#090909",
      input_bg: "#090909",
      bar_bg: "#050505"
    )

    assert_equal t.accent, t.success_fg
    assert_equal t.accent, t.warning_fg
    assert_equal t.accent, t.error_fg
    assert_equal t.accent, t.info_fg
    assert_equal t.dim, t.muted_fg
    assert_equal t.dim, t.disabled_fg
    assert_equal t.fg, t.bar_fg
    assert_equal t.accent, t.match_fg
  end

  def test_match_fg_can_be_set_apart_from_accent
    t = Thaum::Themes::NORD.with(match_fg: "#abcdef")

    assert_equal "#abcdef", t.match_fg
    assert_equal Thaum::Themes::NORD.accent, t.accent
  end

  # Built-ins leave match_fg to its default, so a filter match is drawn in
  # the theme's accent.
  def test_built_in_themes_draw_matches_in_accent
    Thaum::Themes::BY_NAME.each do |name, theme|
      assert_equal theme.accent, theme.match_fg, name.to_s
    end
  end

  def test_bar_fg_can_be_set_apart_from_fg
    t = Thaum::Themes::NORD.with(bar_fg: "#abcdef")

    assert_equal "#abcdef", t.bar_fg
    refute_equal t.fg, t.bar_fg
  end

  # Built-ins leave bar_fg to its default, so bars render as they did
  # before the token existed, except where fg is too faint on bar_bg.
  def test_built_in_themes_draw_bar_text_in_fg_unless_it_is_too_faint
    Thaum::Themes::BY_NAME.except(:solarized_light).each do |name, theme|
      assert_equal theme.fg, theme.bar_fg, name.to_s
    end
  end

  def test_match_fg_contrasts_with_bg
    Thaum::Themes::BY_NAME.each do |name, theme|
      ratio = Thaum::Rendering::Color.contrast_ratio(hex_a: theme.match_fg, hex_b: theme.bg)
      assert_operator ratio, :>=, 2.5, name.to_s
    end
    faint = Thaum::Themes::NORD.with(match_fg: Thaum::Themes::NORD.bg)
    assert_raises(ArgumentError) { Thaum::Themes.send(:validate_theme!, name: :faint, theme: faint) }
  end

  def test_bar_fg_contrasts_with_bar_bg
    Thaum::Themes::BY_NAME.each do |name, theme|
      ratio = Thaum::Rendering::Color.contrast_ratio(hex_a: theme.bar_fg, hex_b: theme.bar_bg)
      assert_operator ratio, :>=, 4.0, name.to_s
    end
  end

  def test_names_match_lookup_keys
    assert_equal Thaum::Themes::BY_NAME.keys, Thaum::Themes.names
  end

  def test_lookup_raises_for_unknown_theme
    err = assert_raises(ArgumentError) { Thaum::Themes[:nope] }
    assert_match(/unknown theme/, err.message)
  end

  def test_validation_rejects_bad_contrast
    bad = Thaum::Theme.new(
      bg: "#111111",
      fg: "#111111",
      accent: "#222222",
      border: "#222222",
      dim: "#222222",
      selection: "#111111",
      selection_fg: "#111111",
      pressed: "#111111",
      input_bg: "#111111",
      bar_bg: "#111111"
    )

    err = assert_raises(ArgumentError) do
      Thaum::Themes.send(:validate_theme!, name: :bad, theme: bad)
    end
    assert_match(%r{theme bad contrast too low for fg/bg}, err.message)
  end

  # A Theme is a resolved palette: defaults are filled in once, at
  # construction, and with changes only the members it names.
  def test_with_keeps_members_that_defaulted_from_the_one_it_changes
    t = Thaum::Theme.new(
      bg: "#000000", fg: "#ffffff", accent: "#00aaff", border: "#333333",
      dim: "#777777", selection: "#111111", selection_fg: "#ffffff",
      pressed: "#090909", input_bg: "#090909", bar_bg: "#050505"
    )
    changed = t.with(fg: "#eeeeee", selection: "#222222", accent: "#ff8800", dim: "#666666")

    assert_equal "#ffffff", changed.bar_fg
    assert_equal "#111111", changed.hover
    %i[success_fg warning_fg error_fg info_fg match_fg].each do |key|
      assert_equal "#00aaff", changed.public_send(key), key
    end
    %i[muted_fg disabled_fg].each { |key| assert_equal "#777777", changed.public_send(key), key }
  end

  def test_selection_is_distinct_from_bg_at_256_colors
    assert_empty themes_where_same(:selection, :bg, capability: :"256")
  end

  # Tabs draws the active tab in selection on a bar_bg strip.
  def test_selection_is_distinct_from_bar_bg_at_256_colors
    assert_empty themes_where_same(:selection, :bar_bg, capability: :"256")
  end

  # Button shows hover/focus and pressed through these two backgrounds.
  def test_hover_is_distinct_from_bg_and_pressed_at_256_colors
    assert_empty themes_where_same(:hover, :bg, capability: :"256")
    assert_empty themes_where_same(:hover, :pressed, capability: :"256")
  end

  def test_contrast_rules_hold_at_256_colors_outside_the_known_gaps
    assert_equal CONTRAST_GAPS.fetch(:"256"), contrast_gaps(:"256")
  end

  def test_contrast_rules_hold_at_16_colors_outside_the_known_gaps
    assert_equal CONTRAST_GAPS.fetch(:ansi), contrast_gaps(:ansi)
  end

  private

  def themes_where_same(one, other, capability:)
    Thaum::Themes::BY_NAME.select do |_name, theme|
      escapes = [one, other].map do |key|
        Thaum::Rendering::Color.to_escape(theme.public_send(key), capability: capability, base: 48)
      end
      escapes.uniq.one?
    end.keys
  end

  def contrast_gaps(capability)
    Thaum::Themes::BY_NAME.transform_values { |theme| missed_rules(theme, capability: capability) }
                          .reject { |_name, missed| missed.empty? }
  end

  def missed_rules(theme, capability:)
    missed = Thaum::Themes::CONTRAST_RULES.reject do |fg_key, bg_key, min|
      bg = displayed_hex(theme.public_send(bg_key), capability: capability)
      fg = displayed_hex(theme.public_send(fg_key), capability: capability, against: theme.public_send(bg_key))
      Thaum::Rendering::Color.contrast_ratio(hex_a: fg, hex_b: bg) >= min
    end
    missed.map { |fg_key, bg_key, _min| :"#{fg_key}/#{bg_key}" }
  end
end
