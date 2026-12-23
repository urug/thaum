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

  # A Sigil mounted during a context delivery (an on_update repartitions it
  # in) asks for context from its on_mount. Its Event waits until the
  # delivery ends, then reaches the App, and the App updates the context.
  ContextAskedEvent = Thaum::Event.define(:n)

  class AskingSigil
    include Thaum::Sigil

    attr_reader :contexts

    def initialize = @contexts = []
    def on_mount = emit(ContextAskedEvent.new(n: 2))
    def on_update(context) = @contexts << context
    def render(canvas:, theme:) = nil
  end

  class ShowOnUpdateSigil
    include Thaum::Sigil

    def on_update(context) = (@thaum_app.show_late! if context[:n] == 1)
    def render(canvas:, theme:) = nil
  end

  class LateMountApp
    include Thaum::App

    event_mapping ContextAskedEvent => :context_asked

    attr_reader :late, :log

    def initialize
      @trigger = ShowOnUpdateSigil.new
      @late = AskingSigil.new
      @shown = false
    end

    def go = update_context(n: 1)

    def show_late!
      @shown = true
      repartition
    end

    def partition
      trigger = @trigger
      late = @shown ? @late : nil
      vertical do
        region(height: 1) { trigger }
        region(height: 1) { late }
      end
    end

    private

    def context_asked(event) = update_context(n: event.n)
  end

  def test_a_sigil_mounted_during_a_delivery_asks_for_context_from_on_mount
    Thaum::Test::Harness.run(LateMountApp.new, cols: 20, rows: 3) do |h|
      _out, err = capture_io { h.app.go }

      assert_empty err
      assert_equal [{ n: 1 }, { n: 2 }], h.app.late.contexts
    end
  end

  # The Sigil, mounted at startup, asks from on_mount; the App answers at
  # once, so the Sigil gets on_update while still in on_mount. An emit from
  # that on_update still raises rather than waiting.
  def test_emit_from_on_update_still_raises_while_the_node_is_mounting
    app = LateMountApp.new
    app.show_late!
    app.late.define_singleton_method(:on_update) do |context|
      super(context)
      emit(ContextAskedEvent.new(n: 9)) if context[:n] == 2
    end
    _out, err = capture_io do
      Thaum::Test::Harness.run(app, cols: 20, rows: 3) { nil }
    end

    assert_match(/EmitFromUpdateError/, err)
    refute_includes app.late.contexts, { n: 9 }
  end

  # Waiting emits go out in the order they were made, after every block
  # thaum_after_update holds, even when handling one mounts a node that
  # emits again or a block updates the context.
  TaggedEvent = Thaum::Event.define(:tag)

  class Emitter
    include Thaum::Sigil

    def initialize(tag) = @tag = tag
    def on_mount = emit(TaggedEvent.new(tag: @tag))
    def render(canvas:, theme:) = nil
  end

  class StageOnUpdate
    include Thaum::Sigil

    attr_accessor :hook

    def on_update(context) = hook&.call(context)
    def render(canvas:, theme:) = nil
  end

  class OrderApp
    include Thaum::App

    event_mapping TaggedEvent => :tagged

    attr_reader :log, :trigger

    def initialize
      @log = []
      @trigger = StageOnUpdate.new
      @stages = []
    end

    def change_context(hash) = update_context(hash)

    def show!(*sigils)
      @stages.concat(sigils)
      repartition
    end

    def partition
      sigils = [@trigger, *@stages]
      vertical { sigils.each { |s| region(height: 1) { s } } }
    end

    private

    def tagged(event)
      @log << event.tag
      update_context(n: event.tag)
    end
  end

  def test_waiting_emits_go_out_in_the_order_they_were_made
    app = OrderApp.new
    app.trigger.hook = lambda do |context|
      app.show!(Emitter.new(:a), Emitter.new(:b)) if context[:n] == 1
      app.show!(Emitter.new(:c)) if context[:n] == :a
    end
    Thaum::Test::Harness.run(app, cols: 20, rows: 6) do
      app.change_context(n: 1)

      assert_equal %i[a b c], app.log
    end
  end

  def test_waiting_emits_go_out_after_every_after_update_block
    app = OrderApp.new
    app.trigger.hook = lambda do |context|
      next unless context[:n] == 1

      app.thaum_after_update(:one) do
        app.log << :one
        app.change_context(n: :from_block)
      end
      app.thaum_after_update(:two) { app.log << :two }
      app.show!(Emitter.new(:a))
    end
    Thaum::Test::Harness.run(app, cols: 20, rows: 6) do
      app.change_context(n: 1)

      assert_equal %i[one two a], app.log
    end
  end
end
