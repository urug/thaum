# frozen_string_literal: true

require "test_helper"

class TestThemeRegistry < Minitest::Test
  PALETTE = {
    bg: "#000000", fg: "#ffffff", accent: "#00aaff", border: "#333333",
    dim: "#777777", selection: "#111111", selection_fg: "#ffffff",
    pressed: "#090909", input_bg: "#090909", bar_bg: "#050505"
  }.freeze

  def teardown
    %i[app_dark app_light app_prebuilt app_strings].each do |name|
      Thaum::Themes.unregister(name)
    end
  end

  def test_register_builds_a_theme_from_a_palette_and_looks_it_up_by_name
    Thaum::Themes.register(app_dark: PALETTE)

    assert_equal Thaum::Theme.new(**PALETTE), Thaum::Themes[:app_dark]
  end

  def test_register_takes_several_themes_and_lists_them_after_the_built_ins
    built_ins = Thaum::Themes.names
    Thaum::Themes.register(app_dark: PALETTE, app_light: PALETTE.merge(accent: "#0055aa"))

    assert_equal built_ins + %i[app_dark app_light], Thaum::Themes.names
    assert_equal "#0055aa", Thaum::Themes[:app_light].accent
  end

  def test_register_returns_the_themes_it_registered
    registered = Thaum::Themes.register(app_dark: PALETTE)

    assert_equal({ app_dark: Thaum::Themes[:app_dark] }, registered)
  end

  def test_register_takes_a_built_theme
    theme = Thaum::Themes[:nord].with(accent: "#ff8800", match_fg: "#ff8800")
    Thaum::Themes.register(app_prebuilt: theme)

    assert_same theme, Thaum::Themes[:app_prebuilt]
  end

  # A palette read from YAML or JSON has String keys.
  def test_register_takes_a_palette_with_string_keys
    Thaum::Themes.register(app_strings: PALETTE.transform_keys(&:to_s))

    assert_equal Thaum::Theme.new(**PALETTE), Thaum::Themes[:app_strings]
  end

  def test_register_raises_for_a_name_already_registered
    err = assert_raises(ArgumentError) { Thaum::Themes.register(nord: PALETTE) }

    assert_match(/theme :nord is already registered/, err.message)
    refute_equal Thaum::Theme.new(**PALETTE), Thaum::Themes[:nord]
  end

  def test_register_raises_for_low_contrast_and_registers_none_of_the_call
    faint = PALETTE.merge(fg: "#050505")

    err = assert_raises(ArgumentError) do
      Thaum::Themes.register(app_dark: PALETTE, app_light: faint)
    end

    assert_match(%r{theme app_light contrast too low for fg/bg}, err.message)
    refute_includes Thaum::Themes.names, :app_dark
  end

  def test_register_names_the_theme_when_a_palette_has_an_unknown_token
    err = assert_raises(ArgumentError) do
      Thaum::Themes.register(app_dark: PALETTE.merge(backgrund: "#000000"))
    end

    assert_match(/theme :app_dark: unknown keyword: :backgrund/, err.message)
  end

  def test_register_names_the_theme_when_a_palette_misses_a_required_token
    err = assert_raises(ArgumentError) do
      Thaum::Themes.register(app_dark: PALETTE.except(:bg))
    end

    assert_match(/theme :app_dark: missing keyword: :bg/, err.message)
  end

  def test_register_rejects_a_value_that_is_neither_a_palette_nor_a_theme
    err = assert_raises(ArgumentError) { Thaum::Themes.register(app_dark: "#000000") }

    assert_match(/theme :app_dark must be a Hash of colors or a Thaum::Theme/, err.message)
  end

  def test_to_h_is_a_frozen_snapshot
    before = Thaum::Themes.to_h
    Thaum::Themes.register(app_dark: PALETTE)

    assert_predicate before, :frozen?
    refute_includes before.keys, :app_dark
    assert_includes Thaum::Themes.to_h.keys, :app_dark
  end

  def test_built_in_themes_cannot_be_unregistered
    assert_raises(ArgumentError) { Thaum::Themes.unregister(:nord) }
    assert_includes Thaum::Themes.names, :nord
  end
end
