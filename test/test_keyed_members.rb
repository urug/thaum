# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# `partition` re-runs on every resize, resume and repartition, and the
# repartition diff compares leaves by identity. `member(key) { ... }` keeps one
# instance per key per Layout node so state survives those passes.
class TestKeyedMembers < Minitest::Test
  # Builds its input inline: a new TextInput every pass.
  class InlineApp
    include Thaum::App

    def partition
      vertical { region(height: 1) { Thaum::TextInput.new } }
    end
  end

  class KeyedApp
    include Thaum::App

    attr_accessor :show_name
    attr_reader :builds

    def initialize
      @show_name = true
      @builds = 0
    end

    def partition
      vertical do
        region(height: 1) { member(:name) { build_name } } if show_name
        region(height: 1) { member(:ok) { Thaum::Button.new(label: "OK") } }
      end
    end

    def reset_name! = forget(:name)

    private

    def build_name
      @builds += 1
      Thaum::TextInput.new
    end
  end

  class Panel
    include Thaum::Octagram

    def partition
      vertical { region(height: 1) { member(:field) { Thaum::TextInput.new } } }
    end
  end

  class TwoPanelApp
    include Thaum::App

    attr_reader :panel_builds

    def initialize = @panel_builds = 0

    def partition
      vertical do
        region(height: 1) { member(:left)  { build_panel } }
        region(height: 1) { member(:right) { build_panel } }
      end
    end

    private

    def build_panel
      @panel_builds += 1
      Panel.new
    end
  end

  def test_inline_sigil_loses_typed_text_across_resize
    Thaum::Test::Harness.run(InlineApp.new, cols: 20, rows: 3) do |h|
      h.app.focus(h.app.thaum_leaf_sigils.first)
      h.type("Ada")
      h.resize(30, 4)

      assert_equal "", h.app.thaum_leaf_sigils.first.value
    end
  end

  def test_keyed_member_keeps_typed_text_and_focus_across_resize
    Thaum::Test::Harness.run(KeyedApp.new, cols: 20, rows: 3) do |h|
      input = h.app.thaum_leaf_sigils.first
      h.app.focus(input)
      h.type("Ada")
      h.resize(30, 4)

      assert_equal "Ada", h.app.thaum_leaf_sigils.first.value
      assert_same input, h.app.thaum_leaf_sigils.first
      assert_same input, h.focused
      assert_equal 1, h.app.builds
    end
  end

  def test_unused_key_keeps_its_instance_when_shown_again
    Thaum::Test::Harness.run(KeyedApp.new, cols: 20, rows: 3) do |h|
      input = h.app.thaum_leaf_sigils.first
      h.app.focus(input)
      h.type("Ada")

      h.app.show_name = false
      h.app.repartition
      refute_includes h.app.thaum_leaf_sigils, input

      h.app.show_name = true
      h.app.repartition

      assert_same input, h.app.thaum_leaf_sigils.first
      assert_equal "Ada", input.value
      assert input.thaum_mounted
      assert_equal 1, h.app.builds
    end
  end

  def test_forget_builds_a_fresh_instance_on_the_next_pass
    Thaum::Test::Harness.run(KeyedApp.new, cols: 20, rows: 3) do |h|
      input = h.app.thaum_leaf_sigils.first

      assert_same input, h.app.reset_name!
      h.app.repartition

      refute_same input, h.app.thaum_leaf_sigils.first
      refute input.thaum_mounted
      assert_equal 2, h.app.builds
      assert_nil h.app.send(:forget, :missing)
    end
  end

  class TrackedInput < Thaum::TextInput
    attr_reader :unmounts

    def initialize(...)
      super
      @unmounts = 0
    end

    def on_unmount = (@unmounts += 1)
  end

  class ResetApp
    include Thaum::App

    def partition
      vertical do
        region(height: 1) { member(:name) { TrackedInput.new } }
        region(height: 1) { member(:ok) { Thaum::Button.new(label: "OK") } }
      end
    end

    def reset_form
      forget(:name)
      repartition
    end
  end

  def test_forget_and_repartition_resets_a_typed_field
    Thaum::Test::Harness.run(ResetApp.new, cols: 20, rows: 3) do |h|
      old = h.app.thaum_leaf_sigils.first
      h.app.focus(old)
      h.type("Ada")

      h.app.reset_form
      fresh = h.app.thaum_leaf_sigils.first

      refute_same old, fresh
      assert_equal 1, old.unmounts
      refute old.thaum_mounted
      assert fresh.thaum_mounted
      assert_equal "", fresh.value
      refute_same old, h.focused
      assert h.focused.nil? || h.focused.thaum_mounted, "focus must land on a mounted Sigil or nothing"
    end
  end

  def test_keys_are_per_layout_node_and_work_for_octagrams
    Thaum::Test::Harness.run(TwoPanelApp.new, cols: 20, rows: 3) do |h|
      left, right = h.app.thaum_leaf_sigils

      refute_same left, right

      h.resize(30, 4)

      assert_equal [left, right], h.app.thaum_leaf_sigils
      assert_equal 2, h.app.panel_builds
    end
  end

  # Keys belong to the holder object, so an Octagram built anew each pass
  # brings an empty key table and rebuilds what it keys.
  class KeyingForm
    include Thaum::Octagram

    def partition = vertical { region(height: 1) { member(:name) { Thaum::TextInput.new } } }
  end

  class InlineHolderApp
    include Thaum::App

    def partition = vertical { region(height: 1) { KeyingForm.new } }
  end

  class KeyedHolderApp
    include Thaum::App

    def partition = vertical { region(height: 1) { member(:form) { KeyingForm.new } } }
  end

  def test_a_member_keyed_inside_an_inline_octagram_is_rebuilt_each_pass
    Thaum::Test::Harness.run(InlineHolderApp.new, cols: 20, rows: 3) do |h|
      before = h.app.thaum_leaf_sigils.first

      h.resize(25, 4)

      refute_same before, h.app.thaum_leaf_sigils.first
      refute before.thaum_mounted
    end
  end

  def test_keying_the_holder_keeps_the_members_it_keys
    Thaum::Test::Harness.run(KeyedHolderApp.new, cols: 20, rows: 3) do |h|
      before = h.app.thaum_leaf_sigils.first

      h.resize(25, 4)

      assert_same before, h.app.thaum_leaf_sigils.first
    end
  end

  def test_lookup_without_a_block_returns_the_built_instance
    Thaum::Test::Harness.run(KeyedApp.new, cols: 20, rows: 3) do |h|
      assert_same h.app.thaum_leaf_sigils.first, h.app.send(:member, :name)
    end
  end

  def test_lookup_of_an_unbuilt_key_raises_key_error
    error = assert_raises(KeyError) { KeyedApp.new.send(:member, :missing) }

    assert_includes error.message, "member(:missing) isn't built yet"
  end

  def test_lookup_after_forget_raises_key_error
    Thaum::Test::Harness.run(KeyedApp.new, cols: 20, rows: 3) do |h|
      h.app.reset_name!

      assert_raises(KeyError) { h.app.send(:member, :name) }
    end
  end

  # The same key in two regions is one instance in two places: the second
  # placement would take its rect and leave the first region blank.
  class DuplicateKeyApp
    include Thaum::App

    attr_accessor :octagram

    def partition
      vertical do
        2.times { region(height: 1) { octagram ? member(:panel) { Panel.new } : member(:a) { Thaum::TextInput.new } } }
      end
    end
  end

  def screen = Thaum::Rect.new(x: 0, y: 0, width: 20, height: 3)

  def test_same_key_in_two_regions_raises_layout_error
    error = assert_raises(Thaum::LayoutError) { DuplicateKeyApp.new.thaum_run_partition(rect: screen) }

    assert_match(/Thaum::TextInput.*two regions.*DuplicateKeyApp/, error.message)
  end

  def test_same_octagram_in_two_regions_raises_layout_error
    app = DuplicateKeyApp.new
    app.octagram = true

    assert_raises(Thaum::LayoutError) { app.thaum_run_partition(rect: screen) }
  end

  def test_lookups_of_a_placed_key_are_still_allowed
    Thaum::Test::Harness.run(KeyedApp.new, cols: 20, rows: 3) do |h|
      h.resize(30, 4)

      assert_same h.app.send(:member, :name), h.app.send(:member, :name)
    end
  end

  # A node built in a pass whose partition raised was never mounted or wired,
  # so the next pass reuses it as if it had just been built.
  class FailingPassApp
    include Thaum::App

    attr_accessor :extra, :boom
    attr_reader :builds

    def initialize = @builds = 0

    def partition
      vertical do
        region(height: 1) { member(:ok) { Thaum::Button.new(label: "OK") } }
        region(height: 1) { member(:panel) { build_panel } } if extra
        region(height: 1) { raise "boom" } if boom
      end
    end

    private

    def build_panel
      @builds += 1
      Panel.new
    end
  end

  def test_a_node_built_in_a_failed_pass_mounts_once_on_the_next
    Thaum::Test::Harness.run(FailingPassApp.new, cols: 20, rows: 3) do |h|
      h.app.extra = h.app.boom = true
      capture_io { h.app.repartition }
      panel = h.app.send(:member, :panel)

      assert_nil panel.thaum_mounted

      h.app.boom = false
      h.app.repartition
      field = h.app.thaum_leaf_sigils.last
      h.app.focus(field)
      h.type("yo")

      assert panel.thaum_mounted
      assert_equal "yo", field.value
      assert_equal 1, h.app.builds
    end
  end
end
