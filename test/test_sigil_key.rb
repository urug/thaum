# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# `partition` re-runs on every resize, resume and repartition, and the
# repartition diff compares leaves by identity. `sigil(key) { ... }` keeps one
# instance per key per Layout node so state survives those passes.
class TestSigilKey < Minitest::Test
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
        region(height: 1) { sigil(:name) { build_name } } if show_name
        region(height: 1) { sigil(:ok) { Thaum::Button.new(label: "OK") } }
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
      vertical { region(height: 1) { sigil(:field) { Thaum::TextInput.new } } }
    end
  end

  class TwoPanelApp
    include Thaum::App

    attr_reader :panel_builds

    def initialize = @panel_builds = 0

    def partition
      vertical do
        region(height: 1) { sigil(:left)  { build_panel } }
        region(height: 1) { sigil(:right) { build_panel } }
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
      h.app.focus(h.app.leaf_sigils.first)
      h.type("Ada")
      h.resize(30, 4)

      assert_equal "", h.app.leaf_sigils.first.value
    end
  end

  def test_keyed_sigil_keeps_typed_text_and_focus_across_resize
    Thaum::Test::Harness.run(KeyedApp.new, cols: 20, rows: 3) do |h|
      input = h.app.leaf_sigils.first
      h.app.focus(input)
      h.type("Ada")
      h.resize(30, 4)

      assert_equal "Ada", h.app.leaf_sigils.first.value
      assert_same input, h.app.leaf_sigils.first
      assert_same input, h.focused
      assert_equal 1, h.app.builds
    end
  end

  def test_unused_key_keeps_its_instance_when_shown_again
    Thaum::Test::Harness.run(KeyedApp.new, cols: 20, rows: 3) do |h|
      input = h.app.leaf_sigils.first
      h.app.focus(input)
      h.type("Ada")

      h.app.show_name = false
      h.app.repartition
      refute_includes h.app.leaf_sigils, input

      h.app.show_name = true
      h.app.repartition

      assert_same input, h.app.leaf_sigils.first
      assert_equal "Ada", input.value
      assert input.thaum_mounted
      assert_equal 1, h.app.builds
    end
  end

  def test_forget_builds_a_fresh_instance_on_the_next_pass
    Thaum::Test::Harness.run(KeyedApp.new, cols: 20, rows: 3) do |h|
      input = h.app.leaf_sigils.first

      assert_same input, h.app.reset_name!
      h.app.repartition

      refute_same input, h.app.leaf_sigils.first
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
        region(height: 1) { sigil(:name) { TrackedInput.new } }
        region(height: 1) { sigil(:ok) { Thaum::Button.new(label: "OK") } }
      end
    end

    def reset_form
      forget(:name)
      repartition
    end
  end

  def test_forget_and_repartition_resets_a_typed_field
    Thaum::Test::Harness.run(ResetApp.new, cols: 20, rows: 3) do |h|
      old = h.app.leaf_sigils.first
      h.app.focus(old)
      h.type("Ada")

      h.app.reset_form
      fresh = h.app.leaf_sigils.first

      refute_same old, fresh
      assert_equal 1, old.unmounts
      refute old.thaum_mounted
      assert fresh.thaum_mounted
      assert_equal "", fresh.value
      refute_same old, h.focused
      assert h.focused.nil? || h.focused.thaum_mounted, "focus must land on a mounted Sigil or nothing"
    end
  end

  def test_cache_is_per_layout_node_and_works_for_octagrams
    Thaum::Test::Harness.run(TwoPanelApp.new, cols: 20, rows: 3) do |h|
      left, right = h.app.leaf_sigils

      refute_same left, right

      h.resize(30, 4)

      assert_equal [left, right], h.app.leaf_sigils
      assert_equal 2, h.app.panel_builds
    end
  end

  def test_lookup_without_a_block_returns_the_built_instance
    Thaum::Test::Harness.run(KeyedApp.new, cols: 20, rows: 3) do |h|
      assert_same h.app.leaf_sigils.first, h.app.send(:sigil, :name)
    end
  end

  def test_lookup_of_an_unbuilt_key_raises_key_error
    error = assert_raises(KeyError) { KeyedApp.new.send(:sigil, :missing) }

    assert_includes error.message, "sigil(:missing) isn't built yet"
  end

  def test_lookup_after_forget_raises_key_error
    Thaum::Test::Harness.run(KeyedApp.new, cols: 20, rows: 3) do |h|
      h.app.reset_name!

      assert_raises(KeyError) { h.app.send(:sigil, :name) }
    end
  end
end
