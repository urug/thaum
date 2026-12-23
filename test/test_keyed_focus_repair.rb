# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# ADR 0010: when the focused Sigil was forgotten with `forget(key)` by the
# node that keyed it, and that node's next partition pass builds a
# focusable, mounted Sigil under the same key, focus repair puts focus
# there, after a Codex's claim and before the same-slot and initial_focus
# rules, and no other Sigil gets on_focus or on_blur on the way.
class TestKeyedFocusRepair < Minitest::Test
  # A TextInput that logs its focus hooks and can be built unfocusable.
  class Field < Thaum::TextInput
    def initialize(name, log, focusable: true)
      super()
      @name = name
      @log = log
      @focusable = focusable
    end

    def focusable? = @focusable
    def on_focus = @log << "focus #{@name}"
    def on_blur = @log << "blur #{@name}"
    def inspect = "#<Field #{@name}>"
  end

  class Form
    include Thaum::App

    attr_reader :log
    attr_accessor :show_name, :name_focusable

    def initialize
      @log = []
      @show_name = true
      @name_focusable = true
    end

    def partition
      vertical do
        region(height: 1) { member(:name) { Field.new("name", log, focusable: name_focusable) } } if show_name
        region(height: 1) { member(:email) { Field.new("email", log) } }
      end
    end

    def reset_name!(pass: :repartition)
      forget(:name)
      repartition if pass == :repartition
    end

    def name = member(:name)
    def email = member(:email)
  end

  # Keys a Panel and a Field beside it; the Panel's Sigils are what
  # forgetting the Panel would rebuild.
  class Panel
    include Thaum::Octagram

    def initialize(log) = (@log = log)

    def partition
      vertical do
        region(height: 1) { member(:inner) { Field.new("inner", @log) } }
        region(height: 1) { member(:other) { Field.new("other", @log) } }
      end
    end

    def inner = member(:inner)
  end

  class PanelForm
    include Thaum::App

    attr_reader :log

    def initialize = (@log = [])

    def partition
      vertical do
        region(height: 2) { member(:panel) { Panel.new(log) } }
        region(height: 1) { member(:email) { Field.new("email", log) } }
      end
    end

    def reset_panel!
      forget(:panel)
      repartition
    end

    def panel = member(:panel)
  end

  # Builds its other Field inline, so a pass rebuilds every Sigil; with
  # `swapped` the keyed :name moves to the other slot.
  class SwapForm
    include Thaum::App

    attr_reader :log
    attr_accessor :swapped

    def initialize = (@log = [])

    def partition
      log = @log
      name = -> { member(:name) { Field.new("name", log) } }
      other = -> { Field.new("other", log) }
      first, second = swapped ? [other, name] : [name, other]
      vertical do
        region(height: 1) { first.call }
        region(height: 1) { second.call }
      end
    end

    def reset_name!
      forget(:name)
      self.swapped = true
      repartition
    end

    def name = member(:name)
  end

  # Places a Sigil it kept after forgetting it, between :name and :email.
  class KeepForm < Form
    attr_accessor :kept

    def partition
      vertical do
        region(height: 1) { member(:name) { Field.new("name", log) } }
        region(height: 1) { kept } if kept
        region(height: 1) { member(:email) { Field.new("email", log) } }
      end
    end
  end

  # A keyed Panel beside the App's own keyed :name and :email.
  class SideForm < Form
    def partition
      vertical do
        region(height: 1) { member(:name) { Field.new("name", log) } }
        region(height: 1) { member(:email) { Field.new("email", log) } }
        region(height: 2) { member(:panel) { Panel.new(log) } }
      end
    end

    def panel = member(:panel)
  end

  # Resets :name from a Sigil's on_mount, once: the repartition it asks
  # for is deferred until the pass that mounted it is done.
  class Resetter
    include Thaum::Sigil

    def focusable? = false
    def render(canvas:, theme:); end

    def on_mount
      return if @fired

      @fired = true
      thaum_app.reset_name!
    end
  end

  class ResetFromMountForm < Form
    attr_accessor :show_resetter

    def partition
      vertical do
        region(height: 1) { member(:name) { Field.new("name", log) } }
        region(height: 1) { member(:email) { Field.new("email", log) } }
        region(height: 1) { member(:resetter) { Resetter.new } } if show_resetter
      end
    end

    public :forget
  end

  def run_form(app = Form.new, &)
    Thaum::Test::Harness.run(app, cols: 20, rows: 4, &)
  end

  def test_forgetting_the_focused_keyed_sigil_focuses_the_one_rebuilt_under_its_key
    run_form do |h|
      h.app.focus(h.app.name)
      h.type("Ada")
      old = h.app.name
      h.app.log.clear

      h.app.reset_name!

      refute_same old, h.app.name
      assert_same h.app.name, h.focused
      assert_equal "", h.app.name.value
      assert_equal ["blur name", "focus name"], h.app.log
    end
  end

  def test_a_resize_as_the_next_pass_also_follows_the_key
    run_form do |h|
      h.app.focus(h.app.name)
      h.app.log.clear

      h.app.reset_name!(pass: :none)
      h.resize(20, 5)

      assert_same h.app.name, h.focused
      assert_equal ["blur name", "focus name"], h.app.log
    end
  end

  def test_a_key_the_pass_does_not_build_again_falls_through
    run_form do |h|
      h.app.focus(h.app.name)
      h.app.log.clear
      h.app.show_name = false

      h.app.reset_name!

      assert_same h.app.email, h.focused
      assert_equal ["blur name", "focus email"], h.app.log
    end
  end

  def test_a_key_rebuilt_as_an_unfocusable_sigil_falls_through
    run_form do |h|
      h.app.focus(h.app.name)
      h.app.log.clear
      h.app.name_focusable = false

      h.app.reset_name!

      assert_same h.app.email, h.focused
      assert_equal ["blur name", "focus email"], h.app.log
    end
  end

  def test_the_rebuilt_key_wins_over_the_same_slot_rule
    run_form(SwapForm.new) do |h|
      h.app.focus(h.app.name)
      h.app.log.clear

      h.app.reset_name!

      # Every Sigil was rebuilt into the same shape, so the same-slot rule
      # alone would focus the new "other" in :name's old slot.
      assert_same h.app.name, h.focused
      assert_equal ["blur name", "focus name"], h.app.log
    end
  end

  def test_a_forgotten_key_counts_only_until_its_nodes_next_pass
    run_form(KeepForm.new) do |h|
      h.app.focus(h.app.email)
      h.app.kept = h.app.send(:forget, :name)
      h.app.repartition
      h.app.focus(h.app.kept)
      h.app.log.clear

      h.app.kept = nil
      h.app.repartition

      # The kept Sigil was forgotten two passes ago: removing it now is an
      # ordinary removal, and the next survivor is :email, not :name.
      assert_equal "email", h.focused.instance_variable_get(:@name)
      assert_equal ["blur name", "focus email"], h.app.log
    end
  end

  def test_a_forgotten_key_waits_for_its_own_nodes_pass
    run_form(SideForm.new) do |h|
      h.app.focus(h.app.name)
      h.app.log.clear

      h.app.reset_name!(pass: :none)
      h.app.panel.repartition
      h.app.repartition

      assert_same h.app.name, h.focused
      assert_equal ["blur name", "focus name"], h.app.log
    end
  end

  def test_a_forget_during_a_pass_counts_for_the_deferred_pass_it_asks_for
    run_form(ResetFromMountForm.new) do |h|
      h.app.focus(h.app.name)
      old = h.app.name
      h.app.log.clear

      h.app.show_resetter = true
      h.app.repartition

      refute_same old, h.app.name
      assert_same h.app.name, h.focused
      assert_equal ["blur name", "focus name"], h.app.log
    end
  end

  def test_a_forget_before_the_pass_still_counts_when_a_callback_forgets_the_key_again
    run_form(ResetFromMountForm.new) do |h|
      h.app.focus(h.app.name)
      h.app.log.clear

      h.app.forget(:name)
      h.app.show_resetter = true
      h.app.repartition

      # The pass builds a new :name, a callback forgets it again, and the
      # deferred pass builds another: focus follows the key both times.
      assert_same h.app.name, h.focused
      assert_empty(h.app.log.grep(/email/))
    end
  end

  def test_a_forgotten_keyed_octagram_keeps_the_existing_rules
    run_form(PanelForm.new) do |h|
      h.app.focus(h.app.panel.inner)
      h.app.log.clear

      h.app.reset_panel!

      # The layer root keeps the flat successor: the next surviving Sigil.
      assert_equal "email", h.focused.instance_variable_get(:@name)
      assert_equal ["blur inner", "focus email"], h.app.log
    end
  end
end
