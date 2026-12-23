# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Only the App updates the context. update_context replaces the whole
# snapshot, and a node knows neither the App's other keys nor what another
# node last pushed, so update_context is private: a node that wants
# app-wide state changed emits an Event, and the App's event_mapping (or
# on_event) builds the full snapshot and calls update_context.
class TestContextOwnership < Minitest::Test
  ThemeChosenEvent = Thaum::Event.define(:theme)
  SignedOutEvent = Thaum::Event.define

  class SettingsSigil
    include Thaum::Sigil

    attr_reader :contexts

    def initialize = @contexts = []
    def on_update(context) = @contexts << context
    def render(canvas:, theme:) = nil

    # What the framework forbids: pushing a context from a node.
    def choose_by_hand(theme) = @thaum_app.update_context(theme:)

    # What it asks for instead.
    def choose(theme) = emit(ThemeChosenEvent.new(theme:))
    def sign_out = emit(SignedOutEvent.new)
  end

  class SettingsApp
    include Thaum::App

    event_mapping ThemeChosenEvent => :theme_chosen, SignedOutEvent => :signed_out

    attr_reader :settings

    def initialize
      @user = "ada"
      @settings = SettingsSigil.new
    end

    def partition
      settings = @settings
      vertical { region(height: 1) { settings } }
    end

    private

    def theme_chosen(event) = update_context(user: @user, theme: event.theme)
    def signed_out = update_context(theme: :light)
  end

  class SettingsOverlay
    include Thaum::Overlay

    def partition = vertical { region(height: 1) { nil } }
    def choose_by_hand(theme) = thaum_app.update_context(theme:)
  end

  def harness(&) = Thaum::Test::Harness.run(SettingsApp.new, cols: 20, rows: 3, &)

  def test_a_sigil_calling_update_context_raises_no_method_error
    harness do |h|
      assert_raises(NoMethodError) { h.app.settings.choose_by_hand(:dark) }
      assert_empty h.app.settings.contexts
    end
  end

  def test_an_overlay_calling_update_context_raises_no_method_error
    harness do |h|
      overlay = SettingsOverlay.new
      h.app.summon(overlay)

      assert_raises(NoMethodError) { overlay.choose_by_hand(:dark) }
    end
  end

  def test_update_context_from_outside_the_app_raises_no_method_error
    harness do |h|
      assert_raises(NoMethodError) { h.app.update_context(theme: :dark) }
    end
  end

  def test_a_sigil_emits_and_the_apps_mapping_updates_the_whole_context
    harness do |h|
      h.app.settings.choose(:dark)

      assert_equal [{ user: "ada", theme: :dark }], h.app.settings.contexts
    end
  end

  # The new snapshot is the whole context: a key it leaves out is gone.
  def test_update_context_replaces_the_context_rather_than_merging
    harness do |h|
      h.app.settings.choose(:dark)
      h.app.settings.sign_out

      assert_equal({ theme: :light }, h.app.settings.contexts.last)
    end
  end
end
