# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require "thaum/minitest"

# TreeView.new(scrollbar: true) draws a vertical Scrollbar in its last
# column. The bar scrolls the view like the wheel: the cursor stays where
# it is until the next key.
class TestTreeViewScrollbar < Minitest::Test
  include Thaum::Test::SnapshotMatcher

  LEAVES = (1..40).map { |n| "leaf #{n}" }.freeze

  def theme = Thaum::Themes[:catppuccin_mocha]
  def buffer = @buffer ||= Thaum::Rendering::Buffer.new(width: 12, height: 10)

  def canvas
    @canvas ||= Thaum::Rendering::Canvas.new(buffer: buffer, rect: Thaum::Rect.new(x: 0, y: 0, width: 12, height: 10))
  end

  def column(x) = (0...buffer.height).map { |y| buffer.cell(x: x, y: y).char }.join
  def line(y) = (0...buffer.width).map { |x| buffer.cell(x: x, y: y).char }.join

  def tree(scrollbar: true) = Thaum::TreeView.new(roots: Thaum::TreeView.from_hash(LEAVES), scrollbar: scrollbar)

  def test_draws_the_bar_in_the_last_column
    tree.render(canvas: canvas, theme: theme)
    assert_equal "███│││││││", column(11)
    assert_equal "  leaf 1   █", line(0)
  end

  def test_rejects_a_horizontal_bar
    assert_raises(ArgumentError) { Thaum::TreeView.new(roots: [], scrollbar: :horizontal) }
  end

  def test_the_thumb_follows_the_cursor_down
    view = tree
    view.on_key(Thaum::KeyEvent.new(key: :end))
    view.render(canvas: canvas, theme: theme)
    assert_equal "│││││││███", column(11)
    assert_snapshot(actual: buffer.to_text_snapshot, name: "tree_view/scrollbar_end")
  end

  class TreeApp
    include Thaum::App

    attr_reader :tree

    def initialize
      @tree = Thaum::TreeView.new(roots: Thaum::TreeView.from_hash(LEAVES), scrollbar: true)
    end

    def partition
      horizontal do
        region(width: 12) { @tree }
        region(width: :fill) { @rest ||= Thaum::Text.new(content: "") }
      end
    end
  end

  def run_app(&) = Thaum::Test::Harness.run(TreeApp.new, cols: 20, rows: 10, &)

  def test_a_click_on_the_track_pages_without_moving_the_cursor
    run_app do |h|
      h.mouse(action: :press, button: :left, x: 11, y: 8)
      assert_equal 10, h.app.tree.offset
      assert_equal "leaf 1", h.app.tree.current.label
      assert_includes h.text, "leaf 11"
    end
  end

  # A press on the bar is the bar's: it doesn't select the row beside it.
  def test_a_drag_scrolls_and_does_not_select
    run_app do |h|
      h.mouse(action: :press, button: :left, x: 11, y: 1)
      h.mouse(action: :drag, button: :left, x: 3, y: 30)
      assert_equal 30, h.app.tree.offset
      assert_equal "leaf 1", h.app.tree.current.label
    end
  end

  def test_the_next_key_brings_the_cursor_back_into_view
    run_app do |h|
      h.mouse(action: :press, button: :left, x: 11, y: 9).mouse(action: :release, x: 11, y: 9)
      h.key(:down)
      assert_equal "leaf 2", h.app.tree.current.label
      assert_equal 1, h.app.tree.offset
    end
  end
end
