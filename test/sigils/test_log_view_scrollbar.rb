# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require "thaum/minitest"

# LogView.new(scrollbar: true) draws a vertical Scrollbar in its last
# column. Dragging the thumb to the bottom resumes following the tail.
class TestLogViewScrollbar < Minitest::Test
  include Thaum::Test::SnapshotMatcher

  def theme = Thaum::Themes[:catppuccin_mocha]
  def buffer = @buffer ||= Thaum::Rendering::Buffer.new(width: 10, height: 10)

  def canvas
    @canvas ||= Thaum::Rendering::Canvas.new(buffer: buffer, rect: Thaum::Rect.new(x: 0, y: 0, width: 10, height: 10))
  end

  def column(x) = (0...buffer.height).map { |y| buffer.cell(x: x, y: y).char }.join
  def line(y) = (0...buffer.width).map { |x| buffer.cell(x: x, y: y).char }.join

  def log(scrollbar: true)
    Thaum::LogView.new(scrollbar: scrollbar).tap { |l| l.append((1..40).map { |n| "line #{n}" }) }
  end

  def test_follows_the_tail_with_the_thumb_at_the_bottom
    log.render(canvas: canvas, theme: theme)
    assert_equal "│││││││███", column(9)
    assert_equal "line 40  █", line(9)
  end

  def test_rejects_a_horizontal_bar
    assert_raises(ArgumentError) { Thaum::LogView.new(scrollbar: :horizontal) }
  end

  def test_without_a_scrollbar_lines_use_the_full_width
    Thaum::LogView.new.tap { |l| l.append("x" * 12) }.render(canvas: canvas, theme: theme)
    assert_equal "x" * 10, line(0)
  end

  def test_the_paused_marker_stays_left_of_the_bar
    view = log
    view.render(canvas: canvas, theme: theme)
    view.on_key(Thaum::KeyEvent.new(key: :home))
    view.render(canvas: canvas, theme: theme)
    assert_equal "███│││││││", column(9)
    assert_snapshot(actual: buffer.to_text_snapshot, name: "log_view/scrollbar_paused")
  end

  class LogApp
    include Thaum::App

    attr_reader :log

    def initialize
      @log = Thaum::LogView.new(scrollbar: true)
      @log.append((1..40).map { |n| "line #{n}" })
    end

    def partition
      horizontal do
        region(width: 10) { @log }
        region(width: :fill) { @rest ||= Thaum::Text.new(content: "") }
      end
    end
  end

  def run_app(&) = Thaum::Test::Harness.run(LogApp.new, cols: 20, rows: 10, &)

  def test_a_click_above_the_thumb_pages_up_and_stops_following
    run_app do |h|
      h.mouse(action: :press, button: :left, x: 9, y: 0)
      refute_predicate h.app.log, :follow?
      assert_includes h.text, "line 21"
      refute_includes h.text, "line 31"
    end
  end

  def test_dragging_the_thumb_to_the_bottom_resumes_following
    run_app do |h|
      h.mouse(action: :press, button: :left, x: 9, y: 0).mouse(action: :release, x: 9, y: 0)
      h.mouse(action: :press, button: :left, x: 9, y: 5)
      h.mouse(action: :drag, button: :left, x: 9, y: 0)
      refute_predicate h.app.log, :follow?
      assert_includes h.text, "line 1 "
      h.mouse(action: :drag, button: :left, x: 15, y: 30)
      assert_predicate h.app.log, :follow?
    end
  end
end
