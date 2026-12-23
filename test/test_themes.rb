# frozen_string_literal: true

require "test_helper"
require "thaum/minitest"
require "support/terminal_palette"

class TestThemes < Minitest::Test
  include TerminalPalette

  # Themes drawn in the terminal's own palette (:blue, :default). Their
  # colors have no RGB, so the contrast and 256-color checks, which need
  # hex, leave them out; test_ansi_themes and test_low_color_state cover
  # them instead.
  PALETTE_THEMES = %i[ansi_dark ansi_light].freeze

  # Every built-in is all hex or all palette names, and the palette ones
  # are exactly PALETTE_THEMES, so leaving them out of the hex checks
  # can't hide a hex theme, or a hex color in a palette theme.
  def test_palette_themes_are_exactly_the_ones_left_out_of_the_hex_checks
    kinds = Thaum::Themes.to_h.transform_values { |theme| theme.to_h.values.map { |color| color_kind(color) }.uniq }

    assert_empty kinds.reject { |_name, kind| kind.one? }.keys
    assert_equal PALETTE_THEMES.sort, kinds.select { |_name, kind| kind == [:palette] }.keys.sort
  end

  def test_default_theme_has_semantic_tokens
    t = Thaum::Themes::DEFAULT

    refute_nil t.success_fg
    refute_nil t.warning_fg
    refute_nil t.error_fg
    refute_nil t.info_fg
    refute_nil t.muted_fg
    refute_nil t.disabled_fg
  end

  def test_theme_new_defaults_semantic_tokens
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
    t = Thaum::Themes[:nord].with(match_fg: "#abcdef")

    assert_equal "#abcdef", t.match_fg
    assert_equal Thaum::Themes[:nord].accent, t.accent
  end

  # Built-ins leave match_fg to its default, so a filter match is drawn in
  # the theme's accent.
  def test_built_in_themes_draw_matches_in_accent
    Thaum::Themes.to_h.each do |name, theme|
      assert_equal theme.accent, theme.match_fg, name.to_s
    end
  end

  def test_bar_fg_can_be_set_apart_from_fg
    t = Thaum::Themes[:nord].with(bar_fg: "#abcdef")

    assert_equal "#abcdef", t.bar_fg
    refute_equal t.fg, t.bar_fg
  end

  # Built-ins leave bar_fg to its default, so bars render as they did
  # before the token existed, except where fg is too faint on bar_bg.
  def test_built_in_themes_draw_bar_text_in_fg_unless_it_is_too_faint
    Thaum::Themes.to_h.except(:solarized_light, :tokyo_night_day).each do |name, theme|
      assert_equal theme.fg, theme.bar_fg, name.to_s
    end
  end

  def test_match_fg_contrasts_with_bg
    hex_themes.each do |name, theme|
      ratio = Thaum::Rendering::Color.contrast_ratio(hex_a: theme.match_fg, hex_b: theme.bg)
      assert_operator ratio, :>=, 2.5, name.to_s
    end
    faint = Thaum::Themes[:nord].with(match_fg: Thaum::Themes[:nord].bg)
    assert_raises(ArgumentError) { Thaum::Themes.send(:validate_theme!, name: :faint, theme: faint) }
  end

  def test_bar_fg_contrasts_with_bar_bg
    hex_themes.each do |name, theme|
      ratio = Thaum::Rendering::Color.contrast_ratio(hex_a: theme.bar_fg, hex_b: theme.bar_bg)
      assert_operator ratio, :>=, 4.0, name.to_s
    end
  end

  def test_names_match_lookup_keys
    assert_equal Thaum::Themes.to_h.keys, Thaum::Themes.names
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
  # construction, and with changes only the tokens it names.
  def test_with_keeps_tokens_that_defaulted_from_the_one_it_changes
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

  # The CONTRAST_RULES each theme misses once a terminal reduces its colors
  # to 256 or 16, with the ratio it reaches. A new theme, or a change to one,
  # rewrites test/snapshots/theme_contrast_gaps.txt under UPDATE_SNAPSHOTS=1:
  # read the diff before accepting it.
  def test_contrast_gaps_at_reduced_colors
    lines = %i[256 ansi].flat_map do |capability|
      hex_themes.flat_map do |name, theme|
        missed_rules(theme, capability: capability).map { |gap| "#{capability} #{name} #{gap}" }
      end
    end
    assert_snapshot(actual: "#{lines.join("\n")}\n", name: "theme_contrast_gaps")
  end

  private

  def color_kind(color)
    return :hex if Thaum::Rendering::Color.hex?(color)

    Thaum::Rendering::Color::ANSI_16.key?(color) || color == :default ? :palette : :other
  end

  def hex_themes = Thaum::Themes.to_h.except(*PALETTE_THEMES)

  def themes_where_same(one, other, capability:)
    hex_themes.select do |_name, theme|
      escapes = [one, other].map do |key|
        Thaum::Rendering::Color.to_escape(theme.public_send(key), capability: capability, base: 48)
      end
      escapes.uniq.one?
    end.keys
  end

  def missed_rules(theme, capability:)
    Thaum::Themes::CONTRAST_RULES.filter_map do |fg_key, bg_key, min|
      bg = displayed_hex(theme.public_send(bg_key), capability: capability)
      fg = displayed_hex(theme.public_send(fg_key), capability: capability, against: theme.public_send(bg_key))
      ratio = Thaum::Rendering::Color.contrast_ratio(hex_a: fg, hex_b: bg)
      format("%<fg>s/%<bg>s %<ratio>.2f < %<min>.1f", fg: fg_key, bg: bg_key, ratio: ratio, min: min) if ratio < min
    end
  end
end
