# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# The theme is part of the decree (ADR 0008), under :theme in the Hash at
# the decree's one reserved key, :thaum (ADR 0009): a registered name or a
# Thaum::Theme. App#theme reads it, the Painter passes it to every render,
# and a decree that leaves it out puts the app back on Themes::DEFAULT,
# because a decree replaces the last whole. A bare :theme is the app's own.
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
      h.app.issue(thaum: { theme: :dracula })
      h.tick # paints, since the decree requested a render

      assert_equal Thaum::Themes[:dracula], h.app.swatch.themes.last
      assert_equal Thaum::Themes[:dracula], h.app.theme
    end
  end

  def test_a_theme_object_works_as_well_as_a_name
    custom = Thaum::Themes[:nord].with(accent: "#ffb454")

    harness do |h|
      h.app.issue(thaum: { theme: custom })
      h.tick # paints, since the decree requested a render

      assert_same custom, h.app.swatch.themes.last
    end
  end

  # The snapshot is what the App decreed: a name stays a name.
  def test_on_decree_sees_the_theme_as_the_app_passed_it
    harness do |h|
      h.app.issue(thaum: { theme: :dracula }, user: "ada")

      assert_equal({ thaum: { theme: :dracula }, user: "ada" }, h.app.swatch.decrees.last)
    end
  end

  # A theme decreed from on_mount is in place for the very first paint.
  def test_a_theme_decreed_from_on_mount_is_used_for_the_first_paint
    harness(ThemedApp.new(on_mount_decree: { thaum: { theme: :nord } })) do |h|
      assert_equal [Thaum::Themes[:nord]], h.app.swatch.themes.uniq
    end
  end

  # Replacement, not merge: leaving :thaum out falls back to the default.
  def test_a_decree_without_theme_falls_back_to_the_default
    harness do |h|
      h.app.issue(thaum: { theme: :dracula }, user: "ada")
      h.app.issue(user: "grace")
      h.tick # paints, since the decree requested a render

      assert_equal Thaum::Themes::DEFAULT, h.app.swatch.themes.last
      assert_equal Thaum::Themes::DEFAULT, h.app.theme
    end
  end

  # The same when :thaum is there but names no theme.
  def test_a_thaum_hash_without_theme_falls_back_to_the_default
    harness do |h|
      h.app.issue(thaum: { theme: :dracula })
      h.app.issue(thaum: {})

      assert_equal Thaum::Themes::DEFAULT, h.app.theme
    end
  end

  # A bare :theme is the app's own key: Thaum neither checks it nor reads
  # it, so an app that kept something of its own there gets it back in
  # on_decree, untouched, and the theme doesn't change.
  def test_a_bare_theme_key_is_the_apps_own_and_reaches_on_decree_untouched
    harness do |h|
      h.app.issue(theme: "dark", user: "ada")

      assert_equal({ theme: "dark", user: "ada" }, h.app.swatch.decrees.last)
      assert_equal Thaum::Themes::DEFAULT, h.app.theme
    end
  end

  # Even a registered name under a bare :theme sets nothing: the decree
  # names no theme, so the app is back on the default.
  def test_a_registered_name_under_a_bare_theme_key_does_not_set_the_theme
    harness do |h|
      h.app.issue(thaum: { theme: :dracula })
      h.app.issue(theme: :nord)

      assert_equal Thaum::Themes::DEFAULT, h.app.theme
      assert_equal({ theme: :nord }, h.app.swatch.decrees.last)
    end
  end

  # A typo fails at the decree call, not at the next paint, and the
  # previous decree stays: nothing was delivered.
  def test_an_unknown_theme_name_raises_at_the_decree_and_keeps_the_last_decree
    harness do |h|
      h.app.issue(thaum: { theme: :dracula })

      error = assert_raises(ArgumentError) { h.app.issue(thaum: { theme: :draculla }) }
      assert_match(/unknown theme :draculla/, error.message)
      assert_equal Thaum::Themes[:dracula], h.app.theme
      assert_equal 1, h.app.swatch.decrees.size
    end
  end

  def test_a_theme_value_that_is_neither_a_name_nor_a_theme_raises
    harness do |h|
      error = assert_raises(ArgumentError) { h.app.issue(thaum: { theme: "dracula" }) }
      assert_match(/thaum: \{ theme: \} must be a registered theme name \(Symbol\) or a Thaum::Theme/, error.message)
    end
  end

  # nil is neither a name nor a Theme: leaving the theme out means
  # leaving the key out.
  def test_an_explicit_nil_theme_raises_and_keeps_the_last_decree
    harness do |h|
      h.app.issue(thaum: { theme: :dracula })

      assert_raises(ArgumentError) { h.app.issue(thaum: { theme: nil }) }
      assert_equal Thaum::Themes[:dracula], h.app.theme
      assert_equal 1, h.app.swatch.decrees.size
    end
  end

  # :thaum is Thaum's: its value is a Hash of the keys Thaum knows, so a
  # typo inside it fails at the decree rather than quietly meaning nothing.
  def test_a_thaum_value_that_is_not_a_hash_raises_and_keeps_the_last_decree
    harness do |h|
      h.app.issue(thaum: { theme: :dracula })

      error = assert_raises(ArgumentError) { h.app.issue(thaum: :nord) }
      assert_match(/decree :thaum must be a Hash/, error.message)
      assert_equal Thaum::Themes[:dracula], h.app.theme
      assert_equal 1, h.app.swatch.decrees.size
    end
  end

  def test_an_unknown_key_under_thaum_raises_and_keeps_the_last_decree
    harness do |h|
      h.app.issue(thaum: { theme: :dracula })

      error = assert_raises(ArgumentError) { h.app.issue(thaum: { them: :nord }) }
      assert_match(/unknown key :them under decree :thaum/, error.message)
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
    assert_match(/decree\(thaum: \{ theme:/, error.message)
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
