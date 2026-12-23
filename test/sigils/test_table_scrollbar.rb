# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require "thaum/minitest"

# Table.new(scrollbar: true) draws a vertical Scrollbar in its last column,
# beside the data rows only: the header and separator keep the full width.
# The bar scrolls the rows without moving the cursor; the next key brings
# the cursor back into view.
class TestTableScrollbar < Minitest::Test
  include Thaum::Test::SnapshotMatcher

  ROWS = (1..40).map { |n| [n.to_s, "item #{n}"] }.freeze

  def theme = Thaum::Themes[:catppuccin_mocha]
  def buffer = @buffer ||= Thaum::Rendering::Buffer.new(width: 14, height: 12)

  def canvas
    @canvas ||= Thaum::Rendering::Canvas.new(buffer: buffer, rect: Thaum::Rect.new(x: 0, y: 0, width: 14, height: 12))
  end

  def column(x) = (0...buffer.height).map { |y| buffer.cell(x: x, y: y).char }.join
  def line(y) = (0...buffer.width).map { |x| buffer.cell(x: x, y: y).char }.join

  def table(scrollbar: true) = Thaum::Table.new(headers: %w[# name], rows: ROWS, scrollbar: scrollbar)

  def test_the_bar_runs_beside_the_data_rows_only
    table.render(canvas: canvas, theme: theme)
    assert_equal " ─███│││││││", column(13)
    assert_equal "─" * 14, line(1)
    assert_snapshot(actual: buffer.to_text_snapshot, name: "table/scrollbar")
  end

  def test_rows_are_one_column_narrower
    table.render(canvas: canvas, theme: theme)
    assert_equal "1  item 1    █", line(2)
  end

  def test_rejects_a_horizontal_bar
    assert_raises(ArgumentError) { Thaum::Table.new(headers: [], rows: [], scrollbar: :horizontal) }
  end

  def test_the_thumb_follows_the_cursor
    view = table
    view.on_key(Thaum::KeyEvent.new(key: :end))
    view.render(canvas: canvas, theme: theme)
    assert_equal " ─│││││││███", column(13)
  end

  class TableApp
    include Thaum::App

    attr_reader :table

    def initialize
      @table = Thaum::Table.new(headers: %w[# name], rows: ROWS, scrollbar: true)
    end

    def partition
      horizontal do
        region(width: 14) { @table }
        region(width: :fill) { @rest ||= Thaum::Text.new(content: "") }
      end
    end
  end

  def run_app(&) = Thaum::Test::Harness.run(TableApp.new, cols: 20, rows: 12, &)

  def test_a_click_on_the_track_pages_and_keeps_the_cursor
    run_app do |h|
      h.mouse(action: :press, button: :left, x: 13, y: 10)
      assert_equal 10, h.app.table.offset
      assert_equal 0, h.app.table.cursor
      assert_includes h.text, "item 11"
    end
  end

  def test_a_click_on_the_header_beside_the_bar_does_nothing
    run_app do |h|
      h.mouse(action: :press, button: :left, x: 13, y: 0)
      assert_equal 0, h.app.table.offset
    end
  end

  def test_dragging_the_thumb_off_the_bar_pins_at_the_end
    run_app do |h|
      h.mouse(action: :press, button: :left, x: 13, y: 2)
      h.mouse(action: :drag, button: :left, x: 17, y: 40)
      assert_equal 30, h.app.table.offset
      assert_includes h.text, "item 40"
    end
  end

  # rows= used to clamp the offset to the cursor, which the bar can now
  # scroll past: a refresh must not throw that scroll away.
  def test_replacing_the_rows_keeps_a_scroll_the_bar_made
    run_app do |h|
      h.mouse(action: :press, button: :left, x: 13, y: 10).mouse(action: :release, x: 13, y: 10)
      h.app.table.rows = ROWS.dup
      h.tick
      assert_equal 10, h.app.table.offset
      assert_includes h.text, "item 11"
    end
  end

  def test_the_next_key_brings_the_cursor_back_into_view
    run_app do |h|
      h.mouse(action: :press, button: :left, x: 13, y: 10).mouse(action: :release, x: 13, y: 10)
      h.key(:down)
      assert_equal 1, h.app.table.cursor
      assert_equal 1, h.app.table.offset
    end
  end

  # Up at the first row passes the arrow on; it must not also undo the
  # scroll the bar made.
  def test_an_arrow_passed_on_at_the_edge_keeps_a_scroll_the_bar_made
    run_app do |h|
      h.mouse(action: :press, button: :left, x: 13, y: 10).mouse(action: :release, x: 13, y: 10)
      h.key(:up)
      assert_equal 0, h.app.table.cursor
      assert_equal 10, h.app.table.offset
    end
  end
end
