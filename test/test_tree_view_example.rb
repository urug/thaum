# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/tree_view"

# Drives the shipped example through the harness so it can't rot.
class TestTreeViewExample < Minitest::Test
  def run_app(&) = Thaum::Test::Harness.run(TreeViewApp.new, cols: 40, rows: 12, &)

  def test_tree_is_focused_and_shows_collapsed_roots
    run_app do |h|
      assert_kind_of Thaum::TreeView, h.focused
      assert_includes h.text, "▸ lib"
      assert_includes h.text, "▸ test"
    end
  end

  def test_right_expands_with_guides
    run_app do |h|
      h.key(:right)

      assert_includes h.text, "├─▸ thaum"
      assert_includes h.text, "└── thaum.rb"
    end
  end

  def test_picking_a_leaf_shows_its_path
    run_app do |h|
      h.key(:right).key(:right).key(:down).key(:enter)

      assert_equal ["lib/thaum.rb"], h.app.picked
      assert_includes h.text, "lib/thaum.rb"
    end
  end

  def test_left_jumps_to_the_parent
    run_app do |h|
      h.key(:right).key(:right).key(:left)

      assert_equal "lib", h.focused.current.label
    end
  end

  def test_click_on_a_glyph_expands_that_branch
    run_app do |h|
      h.mouse(action: :press, button: :left, x: 0, y: 1)

      assert_includes h.text, "▾ test"
      assert_includes h.text, "test_helper.rb"
    end
  end

  def test_escape_quits
    run_app do |h|
      h.key(:escape)

      refute h.running?
    end
  end
end
