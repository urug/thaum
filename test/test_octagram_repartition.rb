# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Repartitioning an Octagram (rather than the whole App) must keep the App's
# leaf list in sync: focus, mouse focus and Tab traversal all consult it.
class TestOctagramRepartition < Minitest::Test
  class Tracked < Thaum::Button
    attr_reader :unmounts

    def initialize(**)
      super
      @unmounts = 0
    end

    def on_unmount = (@unmounts += 1)
  end

  class Panel
    include Thaum::Octagram

    attr_accessor :two
    attr_reader :a, :b

    def partition
      vertical do
        region(height: 1) { @a ||= Thaum::Button.new(label: "a") }
        region(height: 1) { @b ||= Tracked.new(label: "b") } if two
      end
    end
  end

  class PanelApp
    include Thaum::App

    attr_reader :panel, :outside

    def initialize(two: false)
      @panel = Panel.new
      @panel.two = two
      @outside = Tracked.new(label: "out")
    end

    def partition
      vertical do
        region(height: 2) { @panel }
        region(height: 1) { @outside }
      end
    end
  end

  def run_grown
    Thaum::Test::Harness.run(PanelApp.new, cols: 20, rows: 5) do |h|
      h.app.panel.two = true
      h.app.panel.repartition
      yield h, h.app.panel.b
    end
  end

  def test_app_leaf_list_includes_sigil_added_by_octagram_repartition
    run_grown do |h, _b|
      assert_equal %w[a b out], h.app.thaum_leaf_sigils.map(&:label)
    end
  end

  def test_focus_reaches_sigil_added_by_octagram_repartition
    run_grown do |h, b|
      h.app.focus(b)

      assert_same b, h.focused
    end
  end

  def test_click_focuses_sigil_added_by_octagram_repartition
    run_grown do |h, b|
      h.mouse(action: :press, button: :left, x: 0, y: 1)

      assert_same b, h.focused
    end
  end

  def test_tab_reaches_sigil_added_by_octagram_repartition
    run_grown do |h, b|
      h.app.focus(h.app.panel.a)
      h.key(:tab)

      assert_same b, h.focused
    end
  end

  def test_octagram_repartition_does_not_unmount_leaves_outside_it
    run_grown do |h, _b|
      assert_equal 0, h.app.outside.unmounts
    end
  end

  def test_octagram_repartition_keeps_focus_on_a_sigil_outside_it
    Thaum::Test::Harness.run(PanelApp.new, cols: 20, rows: 5) do |h|
      h.app.focus(h.app.outside)
      h.app.panel.two = true
      h.app.panel.repartition

      assert_same h.app.outside, h.focused
    end
  end

  def test_octagram_repartition_removes_its_dropped_leaves
    Thaum::Test::Harness.run(PanelApp.new(two: true), cols: 20, rows: 5) do |h|
      b = h.app.panel.b
      h.app.panel.two = false
      h.app.panel.repartition

      assert_equal 1, b.unmounts
      assert_equal 0, h.app.outside.unmounts
      assert_equal %w[a out], h.app.thaum_leaf_sigils.map(&:label)
      assert_equal %w[a], h.app.panel.thaum_subtree_leaves.map(&:label)
    end
  end

  # An App focus_order covers Octagram subtrees too, so a leaf the Octagram
  # adds that the App's order omits is reported rather than silently skipped.
  class OrderedApp < PanelApp
    def focus_order = [panel.a, outside]
  end

  def test_octagram_repartition_validates_ancestor_focus_order
    Thaum::Test::Harness.run(OrderedApp.new, cols: 20, rows: 5) do |h|
      h.app.panel.two = true

      error = assert_raises(Thaum::FocusOrderError) { h.app.panel.repartition }
      assert_match(/missing/, error.message)
    end
  end
end
