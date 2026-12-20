# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# A selection drag held past the top or bottom edge keeps scrolling the
# TextArea on each timer fire, even with the pointer standing still.
class TestTextAreaAutoScroll < Minitest::Test
  # The TextArea sits on rows 2..4 of a 10-row screen, so there is room to
  # drag above and below it.
  class AreaApp
    include Thaum::App

    attr_reader :area

    def initialize
      @area = Thaum::TextArea.new(value: (0...20).map { |i| "line#{i}" }.join("\n"))
    end

    def partition
      vertical do
        region(height: 2) { Thaum::Text.new(content: "") }
        region(height: 3) { @area }
        region(height: :fill) { Thaum::Text.new(content: "") }
      end
    end
  end

  def run_app(&)
    app = AreaApp.new
    Thaum::Test::Harness.run(app, cols: 20, rows: 10) { |h| yield h, app.area }
  end

  def row(area) = area.cursor.first

  # The view starts at the end: lines 17..19 on screen rows 2..4.
  def test_drag_above_the_top_scrolls_up_on_each_tick
    run_app do |h, area|
      h.mouse(action: :press, button: :left, x: 0, y: 2)
      h.mouse(action: :drag, button: :left, x: 0, y: 0) # two rows above

      assert_equal 15, row(area)
      h.tick

      assert_equal 13, row(area)
      h.tick

      assert_equal 11, row(area)
      assert_equal [[11, 0], [17, 0]], [area.selection.begin, area.selection.end]
    end
  end

  def test_scrolling_stops_at_the_first_line
    run_app do |h, area|
      h.mouse(action: :press, button: :left, x: 0, y: 2)
      h.mouse(action: :drag, button: :left, x: 0, y: 1)
      20.times { h.tick }

      assert_equal 0, row(area)
      assert_equal "line0", h.buffer.row_text(y: 2).strip
    end
  end

  def test_drag_below_the_bottom_scrolls_down
    run_app do |h, area|
      h.key(:home, ctrl: true)
      h.mouse(action: :press, button: :left, x: 0, y: 2)
      h.mouse(action: :drag, button: :left, x: 0, y: 5) # one row below

      assert_equal 3, row(area)
      h.tick

      assert_equal 4, row(area)
      assert_equal "line4", h.buffer.row_text(y: 4).strip
    end
  end

  def test_release_stops_the_scroll
    run_app do |h, area|
      h.mouse(action: :press, button: :left, x: 0, y: 2)
      h.mouse(action: :drag, button: :left, x: 0, y: 1)
      h.mouse(action: :release, button: :left, x: 0, y: 1)
      h.tick

      assert_equal 16, row(area)
    end
  end

  def test_dragging_back_inside_stops_the_scroll
    run_app do |h, area|
      h.mouse(action: :press, button: :left, x: 0, y: 2)
      h.mouse(action: :drag, button: :left, x: 0, y: 1)
      h.mouse(action: :drag, button: :left, x: 0, y: 3)
      at = row(area)
      h.tick

      assert_equal at, row(area)
    end
  end

  def test_a_lost_release_stops_the_scroll
    run_app do |h, area|
      h.mouse(action: :press, button: :left, x: 0, y: 2)
      h.mouse(action: :drag, button: :left, x: 0, y: 1)
      h.mouse(action: :move, x: 0, y: 1)
      h.tick

      assert_equal 16, row(area)
    end
  end

  # A sideways swipe over the area mid-drag is ignored, like the vertical
  # wheel: it neither scrolls nor ends the drag's auto-scroll.
  def test_a_horizontal_wheel_mid_drag_keeps_the_scroll
    run_app do |h, area|
      h.mouse(action: :press, button: :left, x: 0, y: 2)
      h.mouse(action: :drag, button: :left, x: 0, y: 1)
      h.mouse(action: :scroll, button: :wheel_right, x: 0, y: 3)
      h.tick

      assert_equal 15, row(area)
    end
  end

  def test_an_overlay_opening_mid_drag_stops_the_scroll
    app = AreaApp.new
    Thaum::Test::Harness.run(app, cols: 20, rows: 10) do |h|
      h.mouse(action: :press, button: :left, x: 0, y: 2)
      h.mouse(action: :drag, button: :left, x: 0, y: 1)
      app.summon(TestSupport::PlacedOverlay.new(Thaum::Text.new(content: "hi"), width: 4, x: 10, y: 8))
      h.tick

      assert_equal 16, row(app.area)
    end
  end

  def test_wrapped_rows_scroll_by_visual_row
    app = AreaApp.new
    app.area.wrap = :char
    app.area.value = "abcdefghijklmnopqrstuvwxyz" * 6 # 156 chars, 8 rows at width 20; rows 5..7 shown
    Thaum::Test::Harness.run(app, cols: 20, rows: 10) do |h|
      h.mouse(action: :press, button: :left, x: 0, y: 4) # visual row 7, the last
      h.mouse(action: :drag, button: :left, x: 0, y: 1)  # one row above the top: row 4

      assert_equal [0, 80], app.area.cursor
      h.tick

      assert_equal [0, 60], app.area.cursor
    end
  end
end
