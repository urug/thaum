# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require "thaum/minitest"

# ScrollView.new(scrollbar:) draws a proportional bar in its own last
# column (and, for :horizontal, last row), and the bar takes clicks and
# drags. Without it, ScrollView draws as it always has.
class TestScrollViewScrollbar < Minitest::Test
  include Thaum::Test::SnapshotMatcher

  ROWS = (1..40).map { |n| "row #{n.to_s.rjust(2)} #{'.' * 20}" }.freeze

  def theme = Thaum::Themes[:catppuccin_mocha]
  def buffer = @buffer ||= Thaum::Rendering::Buffer.new(width: 12, height: 10)

  def canvas
    @canvas ||= Thaum::Rendering::Canvas.new(buffer: buffer, rect: Thaum::Rect.new(x: 0, y: 0, width: 12, height: 10))
  end

  def draw(view) = view.render(canvas: canvas, theme: theme)
  def column(x) = (0...buffer.height).map { |y| buffer.cell(x: x, y: y).char }.join
  def line(y) = (0...buffer.width).map { |x| buffer.cell(x: x, y: y).char }.join

  # --- Opt-in ---

  def test_without_a_scrollbar_the_last_column_holds_content_and_indicators
    draw(Thaum::ScrollView.new(rows: ROWS))
    assert_equal "row  1 .....", line(0)
    assert_equal "row 10 ....▼", line(9)
  end

  def test_rejects_an_unknown_scrollbar_value
    error = assert_raises(ArgumentError) { Thaum::ScrollView.new(scrollbar: :sideways) }
    assert_match(/ScrollView scrollbar:/, error.message)
  end

  # --- Vertical ---

  def test_scrollbar_true_draws_a_vertical_bar_in_the_last_column
    draw(Thaum::ScrollView.new(rows: ROWS, scrollbar: true))
    assert_equal "███│││││││", column(11)
  end

  # The bar takes a column from the content, rather than drawing over it.
  def test_content_is_one_column_narrower_with_a_vertical_bar
    draw(Thaum::ScrollView.new(rows: ROWS, scrollbar: :vertical))
    assert_equal "row  1 ....█", line(0)
  end

  def test_the_bar_replaces_the_up_and_down_indicators
    view = Thaum::ScrollView.new(rows: ROWS, scrollbar: true)
    view.on_key(Thaum::KeyEvent.new(key: :page_down))
    draw(view)
    refute_includes buffer.to_text_snapshot, "▲"
    refute_includes buffer.to_text_snapshot, "▼"
  end

  def test_no_thumb_while_every_row_fits
    draw(Thaum::ScrollView.new(rows: ROWS.first(4), scrollbar: true))
    assert_equal "││││││││││", column(11)
  end

  def test_the_thumb_follows_the_offset
    view = Thaum::ScrollView.new(rows: ROWS, scrollbar: true)
    view.on_key(Thaum::KeyEvent.new(key: :end))
    draw(view)
    assert_equal "│││││││███", column(11)
  end

  def test_vertical_snapshot
    view = Thaum::ScrollView.new(rows: ROWS, scrollbar: true)
    view.on_key(Thaum::KeyEvent.new(key: :page_down))
    draw(view)
    assert_snapshot(actual: buffer.to_text_snapshot, name: "scroll_view/scrollbar_vertical")
  end

  # --- Horizontal ---

  def test_horizontal_draws_a_bar_in_the_last_row
    draw(Thaum::ScrollView.new(rows: ROWS, scrollbar: :horizontal))
    assert_equal "█████───────", line(9)
  end

  # Rows are 27 columns in a 12-column view: with a horizontal bar, Right
  # stops where the thumb reaches the end, not one column before the
  # widest row's last, which left the view nearly blank.
  def test_right_stops_at_the_thumbs_end_with_a_horizontal_bar
    view = Thaum::ScrollView.new(rows: ROWS, scrollbar: :horizontal)
    draw(view)
    30.times { view.on_key(Thaum::KeyEvent.new(key: :right)) }
    draw(view)
    assert_equal 15, view.offset_x
    assert_equal "." * 12, line(0)
  end

  # With both, each bar stops short of the corner they would share.
  def test_both_draws_both_bars_and_leaves_the_corner_blank
    draw(Thaum::ScrollView.new(rows: ROWS, scrollbar: :both))
    assert_equal " ", buffer.cell(x: 11, y: 9).char
    assert_equal "█", buffer.cell(x: 11, y: 0).char
    assert_equal "█", buffer.cell(x: 0, y: 9).char
    assert_equal "row  1 ....", line(0)[0, 11]
    assert_snapshot(actual: buffer.to_text_snapshot, name: "scroll_view/scrollbar_both")
  end

  # --- Mouse, through the runtime ---

  class ViewApp
    include Thaum::App

    attr_reader :view

    def initialize(scrollbar: true)
      @view = Thaum::ScrollView.new(rows: ROWS, scrollbar: scrollbar)
    end

    def partition
      horizontal do
        region(width: 12) { @view }
        region(width: :fill) { @rest ||= Thaum::Text.new(content: "") }
      end
    end
  end

  def run_app(scrollbar: true, &) = Thaum::Test::Harness.run(ViewApp.new(scrollbar: scrollbar), cols: 20, rows: 10, &)

  def test_a_click_below_the_thumb_pages_down
    run_app do |h|
      h.mouse(action: :press, button: :left, x: 11, y: 8).mouse(action: :release, button: :left, x: 11, y: 8)
      assert_equal 10, h.app.view.offset_y
      assert_includes h.text, "row 11"
    end
  end

  def test_a_click_above_the_thumb_pages_up
    run_app do |h|
      3.times { h.mouse(action: :press, button: :left, x: 11, y: 9).mouse(action: :release, x: 11, y: 9) }
      assert_equal 30, h.app.view.offset_y
      h.mouse(action: :press, button: :left, x: 11, y: 0)
      assert_equal 20, h.app.view.offset_y
    end
  end

  def test_dragging_the_thumb_scrolls_in_proportion
    run_app do |h|
      h.mouse(action: :press, button: :left, x: 11, y: 0)
      h.mouse(action: :drag, button: :left, x: 11, y: 4)
      assert_equal 17, h.app.view.offset_y
      assert_includes h.text, "row 18"
    end
  end

  # Pointer capture keeps the drag coming once the pointer leaves the bar
  # (here into the Text beside it and past the bottom of the screen).
  def test_a_drag_off_the_bar_keeps_tracking_and_pins_at_the_end
    run_app do |h|
      h.mouse(action: :press, button: :left, x: 11, y: 0)
      h.mouse(action: :drag, button: :left, x: 16, y: 9)
      h.mouse(action: :drag, button: :left, x: 18, y: 9)
      assert_equal 30, h.app.view.offset_y
      h.mouse(action: :release, button: :left, x: 18, y: 9)
      assert_includes h.text, "row 40"
    end
  end

  def test_a_horizontal_drag_scrolls_sideways
    run_app(scrollbar: :horizontal) do |h|
      h.mouse(action: :press, button: :left, x: 0, y: 9)
      h.mouse(action: :drag, button: :left, x: 30, y: 9)
      assert_equal 15, h.app.view.offset_x
    end
  end

  def test_a_click_on_the_content_still_bubbles
    run_app do |h|
      h.mouse(action: :press, button: :left, x: 3, y: 3)
      assert_equal 0, h.app.view.offset_y
    end
  end
end
