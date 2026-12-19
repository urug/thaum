# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Every node in a laid-out tree knows its root: the node at the top of the
# tree it was laid out in. Today the App is the only root. Focus, Tab and
# the leaf index read state from a node's root, so the pointer has to
# follow every way a node joins, moves within or leaves the tree.
class TestRootPointer < Minitest::Test
  class Leaf
    include Thaum::Sigil

    def render(canvas:, theme:); end
  end

  # An Octagram holding the given children, top to bottom.
  class Stack
    include Thaum::Octagram

    attr_accessor :children

    def initialize(children) = @children = children

    def partition
      kids = children
      vertical { kids.each { |c| region(height: 1) { c } } }
    end
  end

  # A plain Layout (no handlers) holding the given children.
  class Plain
    include Thaum::Layout

    attr_accessor :children

    def initialize(children) = @children = children

    def partition
      kids = children
      vertical { kids.each { |c| region(height: 1) { c } } }
    end
  end

  class TreeApp
    include Thaum::App

    attr_reader :top, :left, :right, :plain, :in_left, :in_plain

    def initialize
      @top      = Leaf.new
      @in_left  = Leaf.new
      @in_plain = Leaf.new
      @left     = Stack.new([@in_left])
      @right    = Stack.new([])
      @plain    = Plain.new([@in_plain])
    end

    def partition
      vertical do
        region(height: 1) { @top }
        region(height: 3) { @left }
        region(height: 3) { @right }
        region(height: 3) { @plain }
      end
    end
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 10, &)

  def test_the_app_is_its_own_root
    app = TreeApp.new
    harness(app) { assert_same app, app.thaum_root }
  end

  def test_every_node_laid_out_at_startup_has_the_app_as_its_root
    app = TreeApp.new
    harness(app) do
      [app.top, app.left, app.right, app.plain, app.in_left, app.in_plain].each do |node|
        assert_same app, node.thaum_root, "#{node.class} has the wrong root"
      end
    end
  end

  def test_a_sigil_added_by_a_nested_repartition_gets_the_app_as_its_root
    app = TreeApp.new
    harness(app) do
      added = Leaf.new
      app.right.children = [added]
      app.right.repartition

      assert_same app, added.thaum_root
    end
  end

  def test_a_sigil_added_inside_a_plain_layout_gets_the_app_as_its_root
    app = TreeApp.new
    harness(app) do
      added = Leaf.new
      app.plain.children = [app.in_plain, added]
      app.plain.repartition

      assert_same app, added.thaum_root
    end
  end

  def test_a_node_moved_to_a_sibling_octagram_keeps_the_app_as_its_root
    app = TreeApp.new
    harness(app) do
      moved = app.in_left
      app.right.children = [moved]
      app.left.children  = []
      app.right.repartition
      app.left.repartition

      assert_same app, moved.thaum_root
    end
  end

  def test_a_modal_has_the_app_as_its_root_until_it_is_hidden
    app = TreeApp.new
    harness(app) do
      modal = Leaf.new
      app.show_modal(sigil: modal, width: 4, height: 2)

      assert_same app, modal.thaum_root

      app.hide_modal

      assert_nil modal.thaum_root
    end
  end

  def test_a_node_repartitioned_out_of_the_tree_loses_its_root
    app = TreeApp.new
    harness(app) do
      gone = app.in_left
      app.left.children = []
      app.left.repartition

      assert_nil gone.thaum_root
    end
  end
end
