# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# The theme is the decree's reserved :theme key (ADR 0008): a registered
# name or a Thaum::Theme. App#theme reads it, the Painter passes it to every
# render, and a decree that leaves it out puts the app back on
# Themes::DEFAULT, because a decree replaces the last whole.
class TestThemeInDecree < Minitest::Test
  # Records the theme each render was handed, and each decree.
  class Swatch
    include Thaum::Sigil

    attr_reader :themes, :decrees

    def initialize
      @themes = []
      @decrees = []
    end

    def focusable? = false
    def on_decree(decree) = @decrees << decree
    def render(canvas:, theme:) = @themes << theme
  end

  class ThemedApp
    include Thaum::App

    attr_reader :swatch

    def initialize(on_mount_decree: nil)
      @swatch = Swatch.new
      @on_mount_decree = on_mount_decree
    end

    def partition
      swatch = @swatch
      vertical { region(height: 1) { swatch } }
    end

    def on_mount
      decree(@on_mount_decree) if @on_mount_decree
    end

    def issue(hash) = decree(hash)
  end

  def harness(app = ThemedApp.new, &) = Thaum::Test::Harness.run(app, cols: 20, rows: 3, &)

  def test_render_gets_the_default_theme_before_the_first_decree
    harness do |h|
      assert_equal Thaum::Themes::DEFAULT, h.app.theme
      assert_equal Thaum::Themes::DEFAULT, h.app.swatch.themes.last
    end
  end

  def test_after_decree_theme_by_name_render_gets_that_theme
    harness do |h|
      h.app.issue(theme: :dracula)
      h.tick # paints, since the decree requested a render

      assert_equal Thaum::Themes[:dracula], h.app.swatch.themes.last
      assert_equal Thaum::Themes[:dracula], h.app.theme
    end
  end

  def test_a_theme_object_works_as_well_as_a_name
    custom = Thaum::Themes[:nord].with(accent: "#ffb454")

    harness do |h|
      h.app.issue(theme: custom)
      h.tick # paints, since the decree requested a render

      assert_same custom, h.app.swatch.themes.last
    end
  end

  # The snapshot is what the App decreed: a name stays a name.
  def test_on_decree_sees_the_theme_as_the_app_passed_it
    harness do |h|
      h.app.issue(theme: :dracula, user: "ada")

      assert_equal({ theme: :dracula, user: "ada" }, h.app.swatch.decrees.last)
    end
  end

  # A theme decreed from on_mount is in place for the very first paint.
  def test_a_theme_decreed_from_on_mount_is_used_for_the_first_paint
    harness(ThemedApp.new(on_mount_decree: { theme: :nord })) do |h|
      assert_equal [Thaum::Themes[:nord]], h.app.swatch.themes.uniq
    end
  end

  # Replacement, not merge: leaving :theme out falls back to the default.
  def test_a_decree_without_theme_falls_back_to_the_default
    harness do |h|
      h.app.issue(theme: :dracula, user: "ada")
      h.app.issue(user: "grace")
      h.tick # paints, since the decree requested a render

      assert_equal Thaum::Themes::DEFAULT, h.app.swatch.themes.last
      assert_equal Thaum::Themes::DEFAULT, h.app.theme
    end
  end

  # A typo fails at the decree call, not at the next paint, and the
  # previous decree stays: nothing was delivered.
  def test_an_unknown_theme_name_raises_at_the_decree_and_keeps_the_last_decree
    harness do |h|
      h.app.issue(theme: :dracula)

      error = assert_raises(ArgumentError) { h.app.issue(theme: :draculla) }
      assert_match(/unknown theme :draculla/, error.message)
      assert_equal Thaum::Themes[:dracula], h.app.theme
      assert_equal 1, h.app.swatch.decrees.size
    end
  end

  def test_a_theme_value_that_is_neither_a_name_nor_a_theme_raises
    harness do |h|
      error = assert_raises(ArgumentError) { h.app.issue(theme: "dracula") }
      assert_match(/:theme must be a registered theme name \(Symbol\) or a Thaum::Theme/, error.message)
    end
  end

  # nil is neither a name nor a Theme: leaving the theme out means
  # leaving the key out.
  def test_an_explicit_nil_theme_raises_and_keeps_the_last_decree
    harness do |h|
      h.app.issue(theme: :dracula)

      assert_raises(ArgumentError) { h.app.issue(theme: nil) }
      assert_equal Thaum::Themes[:dracula], h.app.theme
      assert_equal 1, h.app.swatch.decrees.size
    end
  end

  # App#theme is a reader now. An App that still defines its own, in the
  # class or in a module it includes, would silently stop setting the
  # theme, so it raises when it starts.
  def test_an_app_that_defines_theme_raises_when_it_starts
    app = Class.new(ThemedApp) { def theme = Thaum::Themes[:nord] }.new

    error = assert_raises(Thaum::ThemeOverrideError) { harness(app) { nil } }
    assert_match(/decree\(theme:/, error.message)
  end

  module NordTheme
    def theme = Thaum::Themes[:nord]
  end

  def test_an_app_that_includes_a_module_defining_theme_raises_when_it_starts
    app = Class.new(ThemedApp) { include NordTheme }.new

    assert_raises(Thaum::ThemeOverrideError) { harness(app) { nil } }
  end

  def test_an_app_that_prepends_a_module_defining_theme_raises_when_it_starts
    app = Class.new(ThemedApp) { prepend NordTheme }.new

    assert_raises(Thaum::ThemeOverrideError) { harness(app) { nil } }
  end
end
