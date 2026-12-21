# frozen_string_literal: true

require "test_helper"

# Direct tests of the focus-tree queries (Concerns::FocusTree). App-level
# focus tests go through App#focus (Concerns::FocusHandoff), which masks
# some of these results.
class TestFocusTree < Minitest::Test
  class Box
    include Thaum::Sigil
  end

  class Inert
    include Thaum::Sigil

    def focusable? = false
  end

  class Pane
    include Thaum::Octagram

    def initialize(children) = (@children = children)

    def partition
      vertical { @children.each { |c| region(height: :fill) { c } } }
    end
  end

  class Panel
    include Thaum::Octagram

    def initialize(children) = (@children = children)

    def partition
      vertical { @children.each { |c| region(height: :fill) { c } } }
    end
  end

  class ReversedPane < Pane
    def focus_order = @children.reverse
  end

  class MissingPane < Pane
    def focus_order = []
  end

  class StringPane < Pane
    def focus_order = "nope"
  end

  class HostApp
    include Thaum::App

    def initialize(children) = (@children = children)

    def partition
      horizontal { @children.each { |c| region(width: :fill) { c } } }
    end
  end

  def rect = Thaum::Rect.new(x: 0, y: 0, width: 120, height: 24)

  def setup
    @a     = Box.new
    @b     = Box.new
    @c     = Box.new
    @pane  = Pane.new([Inert.new, @a])
    @empty = Panel.new([Inert.new])
    @panel = Panel.new([Inert.new, @b, Inert.new])
    @app   = HostApp.new([Inert.new, @pane, @empty, @panel, @c, Inert.new])
    @app.thaum_run_partition(rect:)
  end

  def test_effective_focus_order_skips_unfocusable_and_recurses
    assert_equal [@a, @b, @c], @app.thaum_effective_focus_order
  end

  def test_effective_focus_order_uses_a_nested_focus_order
    x = Box.new
    y = Box.new
    app = HostApp.new([ReversedPane.new([x, y]), @c])
    app.thaum_run_partition(rect:)

    assert_equal [y, x, @c], app.thaum_effective_focus_order
  end

  def test_focus_scope_units_keep_octagrams_whole_and_drop_empty_ones
    assert_equal [@pane, @panel, @c], @app.thaum_focus_scope_units
    assert_equal [@a], @pane.thaum_focus_scope_units
    assert_equal [@b], @panel.thaum_focus_scope_units
  end

  def test_first_and_last_focusable_leaf_skip_unfocusable
    assert_same @a, @app.thaum_first_focusable_leaf
    assert_same @c, @app.thaum_last_focusable_leaf
    assert_same @b, @panel.thaum_first_focusable_leaf
    assert_same @b, @panel.thaum_last_focusable_leaf
  end

  def test_first_and_last_focusable_leaf_descend_into_nested_layouts
    app = HostApp.new([Inert.new, @pane, @panel, Inert.new])
    app.thaum_run_partition(rect:)

    assert_same @a, app.thaum_first_focusable_leaf
    assert_same @b, app.thaum_last_focusable_leaf
  end

  def test_no_focusable_leaf
    assert_nil @empty.thaum_first_focusable_leaf
    assert_nil @empty.thaum_last_focusable_leaf
    refute_predicate @empty, :thaum_focusable_descendant?
    assert_predicate @panel, :thaum_focusable_descendant?
  end

  def test_layout_subtree_in_order
    assert_equal 2, @pane.thaum_layout_subtree_in_order.size
    assert_same @a, @pane.thaum_layout_subtree_in_order.last
  end

  def test_queries_before_partition
    pane = Pane.new([Box.new])

    assert_empty pane.thaum_layout_subtree_in_order
    assert_empty pane.thaum_effective_focus_order
    assert_empty pane.thaum_focus_scope_units
    assert_nil pane.thaum_first_focusable_leaf
    assert_nil pane.thaum_last_focusable_leaf
    pane.thaum_validate_focus_order_tree
  end

  def test_validate_focus_order_tree_checks_nested_layouts
    app = HostApp.new([MissingPane.new([Box.new])])
    app.thaum_run_partition(rect:)

    err = assert_raises(Thaum::FocusOrderError) { app.thaum_validate_focus_order_tree }
    assert_equal "TestFocusTree::MissingPane#focus_order is invalid: missing TestFocusTree::Box;", err.message
  end

  def test_validate_focus_order_tree_rejects_a_non_array
    app = HostApp.new([StringPane.new([Box.new])])
    app.thaum_run_partition(rect:)

    err = assert_raises(Thaum::FocusOrderError) { app.thaum_validate_focus_order_tree }
    assert_equal "TestFocusTree::StringPane#focus_order must return an Array, got String", err.message
  end

  def test_method_visibility
    public_queries = %i[focus_order thaum_effective_focus_order thaum_validate_focus_order_tree
                        thaum_layout_subtree_in_order thaum_focus_scope_units thaum_first_focusable_leaf
                        thaum_last_focusable_leaf thaum_focusable_descendant?]
    layout_only = Class.new { include Thaum::Layout }
    [layout_only, Panel, HostApp].each do |klass|
      public_queries.each { |m| assert klass.public_method_defined?(m), "#{klass}##{m} should be public" }
      assert klass.private_method_defined?(:validate_focus_order_node)
    end
  end
end
