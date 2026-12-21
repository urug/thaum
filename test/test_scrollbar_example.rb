# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/scrollbar"

# Drives the shipped example through the harness so it can't rot.
class TestScrollbarExample < Minitest::Test
  def run_app(&) = Thaum::Test::Harness.run(ScrollbarApp.new, cols: 90, rows: 30, &)

  def rect(sigil) = sigil.rect

  def test_every_pane_draws_a_bar_in_its_last_column
    run_app do |h|
      app = h.app
      [app.text, app.table, app.tree, app.log].each do |sigil|
        x = rect(sigil).x + rect(sigil).width - 1
        y = rect(sigil).y + rect(sigil).height - 2
        assert_includes %w[│ █], h.buffer.cell(x: x, y: y).char, "#{sigil.class} has no bar"
      end
    end
  end

  def test_dragging_the_scroll_views_thumb_scrolls_it
    run_app do |h|
      bar_x = rect(h.app.text).x + rect(h.app.text).width - 1
      top   = rect(h.app.text).y
      h.mouse(action: :press, button: :left, x: bar_x, y: top)
      h.mouse(action: :drag, button: :left, x: bar_x + 5, y: top + 100)

      assert_equal 200 - (rect(h.app.text).height - 1), h.app.text.offset_y
      assert_includes h.text, "200  the quick"
    end
  end

  def test_the_log_follows_its_tail_as_the_timer_appends
    run_app do |h|
      30.times { h.tick(delta: 0.5) }

      assert_includes h.text, "tick 30"
      assert_predicate h.app.log, :follow?
    end
  end

  # Enter on a Table row, a tree branch and a tree leaf: each emits an event
  # the App acknowledges, so none prints the unhandled-event warning.
  def test_selecting_and_toggling_print_no_warning
    _, err = capture_io do
      run_app do |h|
        h.app.focus(h.app.table)
        h.key(:enter)
        h.app.focus(h.app.tree)
        h.key(:enter).key(:enter).key(:down).key(:enter)
      end
    end

    assert_empty err
  end
end
