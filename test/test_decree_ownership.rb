# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Only the App issues a decree. decree replaces the whole
# snapshot, and a node knows neither the App's other keys nor what another
# node last pushed, so decree is private: a node that wants
# app-wide state changed emits an Event, and the App's event_mapping (or
# on_event) builds the full snapshot and calls decree.
class TestDecreeOwnership < Minitest::Test
  ThemeChosenEvent = Thaum::Event.define(:theme)
  SignedOutEvent = Thaum::Event.define

  class SettingsSigil
    include Thaum::Sigil

    attr_reader :decrees

    def initialize = @decrees = []
    def on_decree(decree) = @decrees << decree
    def render(canvas:, theme:) = nil

    # What the framework forbids: pushing a decree from a node.
    def choose_by_hand(theme) = @thaum_app.decree(thaum: { theme: })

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

    def theme_chosen(event) = decree(user: @user, thaum: { theme: event.theme })
    def signed_out = decree(thaum: { theme: :ansi_light })
  end

  class SettingsOverlay
    include Thaum::Overlay

    def partition = vertical { region(height: 1) { nil } }
    def choose_by_hand(theme) = thaum_app.decree(thaum: { theme: })
  end

  def harness(&) = Thaum::Test::Harness.run(SettingsApp.new, cols: 20, rows: 3, &)

  def test_a_sigil_calling_decree_raises_no_method_error
    harness do |h|
      assert_raises(NoMethodError) { h.app.settings.choose_by_hand(:dracula) }
      assert_empty h.app.settings.decrees
    end
  end

  def test_an_overlay_calling_decree_raises_no_method_error
    harness do |h|
      overlay = SettingsOverlay.new
      h.app.summon(overlay)

      assert_raises(NoMethodError) { overlay.choose_by_hand(:dracula) }
    end
  end

  def test_decree_from_outside_the_app_raises_no_method_error
    harness do |h|
      assert_raises(NoMethodError) { h.app.decree(thaum: { theme: :dracula }) }
    end
  end

  def test_a_sigil_emits_and_the_apps_mapping_issues_the_whole_decree
    harness do |h|
      h.app.settings.choose(:dracula)

      assert_equal [{ user: "ada", thaum: { theme: :dracula } }], h.app.settings.decrees
    end
  end

  # The new snapshot is the whole decree: a key it leaves out is gone.
  def test_a_new_decree_replaces_the_last_rather_than_merging
    harness do |h|
      h.app.settings.choose(:dracula)
      h.app.settings.sign_out

      assert_equal({ thaum: { theme: :ansi_light } }, h.app.settings.decrees.last)
    end
  end

  # A Sigil mounted during a decree delivery (an on_decree repartitions it
  # in) asks for decree from its on_mount. Its Event waits until the
  # delivery ends, then reaches the App, and the App issues a decree.
  DecreeAskedEvent = Thaum::Event.define(:n)

  class AskingSigil
    include Thaum::Sigil

    attr_reader :decrees

    def initialize = @decrees = []
    def on_mount = emit(DecreeAskedEvent.new(n: 2))
    def on_decree(decree) = @decrees << decree
    def render(canvas:, theme:) = nil
  end

  class ShowOnDecreeSigil
    include Thaum::Sigil

    def on_decree(decree) = (@thaum_app.show_late! if decree[:n] == 1)
    def render(canvas:, theme:) = nil
  end

  class LateMountApp
    include Thaum::App

    event_mapping DecreeAskedEvent => :decree_asked

    attr_reader :late, :log

    def initialize
      @trigger = ShowOnDecreeSigil.new
      @late = AskingSigil.new
      @shown = false
    end

    def go = decree(n: 1)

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

    def decree_asked(event) = decree(n: event.n)
  end

  def test_a_sigil_mounted_during_a_delivery_asks_for_decree_from_on_mount
    Thaum::Test::Harness.run(LateMountApp.new, cols: 20, rows: 3) do |h|
      _out, err = capture_io { h.app.go }

      assert_empty err
      assert_equal [{ n: 1 }, { n: 2 }], h.app.late.decrees
    end
  end

  # The Sigil, mounted at startup, asks from on_mount; the App answers at
  # once, so the Sigil gets on_decree while still in on_mount. An emit from
  # that on_decree still raises rather than waiting.
  def test_emit_from_on_decree_still_raises_while_the_node_is_mounting
    app = LateMountApp.new
    app.show_late!
    app.late.define_singleton_method(:on_decree) do |decree|
      super(decree)
      emit(DecreeAskedEvent.new(n: 9)) if decree[:n] == 2
    end
    _out, err = capture_io do
      Thaum::Test::Harness.run(app, cols: 20, rows: 3) { nil }
    end

    assert_match(/EmitFromDecreeError/, err)
    refute_includes app.late.decrees, { n: 9 }
  end

  # Waiting emits go out in the order they were made, after every block
  # thaum_after_decree holds, even when handling one mounts a node that
  # emits again or a block issues a decree.
  TaggedEvent = Thaum::Event.define(:tag)

  class Emitter
    include Thaum::Sigil

    def initialize(tag) = @tag = tag
    def on_mount = emit(TaggedEvent.new(tag: @tag))
    def render(canvas:, theme:) = nil
  end

  class StageOnDecree
    include Thaum::Sigil

    attr_accessor :hook

    def on_decree(decree) = hook&.call(decree)
    def render(canvas:, theme:) = nil
  end

  class OrderApp
    include Thaum::App

    event_mapping TaggedEvent => :tagged

    attr_reader :log, :trigger

    def initialize
      @log = []
      @trigger = StageOnDecree.new
      @stages = []
    end

    def change_decree(hash) = decree(hash)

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
      decree(n: event.tag)
    end
  end

  def test_waiting_emits_go_out_in_the_order_they_were_made
    app = OrderApp.new
    app.trigger.hook = lambda do |decree|
      app.show!(Emitter.new(:a), Emitter.new(:b)) if decree[:n] == 1
      app.show!(Emitter.new(:c)) if decree[:n] == :a
    end
    Thaum::Test::Harness.run(app, cols: 20, rows: 6) do
      app.change_decree(n: 1)

      assert_equal %i[a b c], app.log
    end
  end

  def test_waiting_emits_go_out_after_every_after_decree_block
    app = OrderApp.new
    app.trigger.hook = lambda do |decree|
      next unless decree[:n] == 1

      app.thaum_after_decree(:one) do
        app.log << :one
        app.change_decree(n: :from_block)
      end
      app.thaum_after_decree(:two) { app.log << :two }
      app.show!(Emitter.new(:a))
    end
    Thaum::Test::Harness.run(app, cols: 20, rows: 6) do
      app.change_decree(n: 1)

      assert_equal %i[one two a], app.log
    end
  end

  # A waiting emit from a node that has left the tree by the time the
  # delivery ends is dropped, silently: it reaches neither the App's mapping
  # nor its on_event. The overlay's on_decree runs after the App's whole
  # tree, so it removes the Sigil after the Sigil has mounted and emitted
  # in this same delivery, whatever order the App's nodes are handed it in.
  class HookOverlay
    include Thaum::Overlay

    attr_accessor :hook

    def partition = vertical { region(height: 1) { nil } }
    def on_decree(decree) = hook&.call(decree)
  end

  class DropOrderApp < OrderApp
    attr_reader :unmapped

    def hide!(sigil)
      @stages.delete(sigil)
      repartition
    end

    def on_event(event) = (@unmapped ||= []) << event
  end

  def test_a_waiting_emit_from_a_node_that_left_the_tree_is_dropped_silently
    app = DropOrderApp.new
    gone = Emitter.new(:gone)
    app.trigger.hook = ->(decree) { app.show!(gone) if decree[:n] == 1 }
    overlay = HookOverlay.new
    overlay.hook = lambda do |decree|
      next unless decree[:n] == 1

      assert gone.thaum_mounted, "the Sigil mounts (and emits) before the overlay removes it"
      app.hide!(gone)
    end
    Thaum::Test::Harness.run(app, cols: 20, rows: 6) do
      app.summon(overlay)
      out, err = capture_io { app.change_decree(n: 1) }

      assert_empty out
      assert_empty err
      assert_equal false, gone.thaum_mounted
      assert_empty app.log
      assert_nil app.unmapped
    end
  end
end
