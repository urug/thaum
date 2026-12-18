# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/log_view"

# Drives the shipped example through the harness so it can't rot.
class TestLogViewExample < Minitest::Test
  def run_app(&) = Thaum::Test::Harness.run(LogViewApp.new, cols: 60, rows: 5, &)

  def test_timer_appends_and_the_view_follows_the_tail
    run_app do |h|
      10.times { h.tick(delta: 0.3) }

      assert_equal 10, h.app.log.size
      assert_includes h.text, "00010"
      refute_includes h.text, "00001"
      assert_includes h.text, "following"
    end
  end

  def test_scrolling_up_pauses_and_end_resumes
    run_app do |h|
      10.times { h.tick(delta: 0.3) }
      h.key(:page_up)
      3.times { h.tick(delta: 0.3) }

      refute_includes h.text, "00013"
      assert_includes h.text, "paused"

      h.key(:end).tick(delta: 0.3)

      assert_includes h.text, "00014"
      assert_includes h.text, "following"
    end
  end

  def test_wheel_pauses_following
    run_app do |h|
      10.times { h.tick(delta: 0.3) }
      h.mouse(action: :press, button: :wheel_up, x: 1, y: 1)

      refute_predicate h.app.log, :follow?
    end
  end

  def test_an_actions_result_is_appended
    run_app do |h|
      h.key("a")

      assert_includes h.text, "fetch #1 done"
    end
  end

  def test_c_clears_and_escape_quits
    run_app do |h|
      3.times { h.tick(delta: 0.3) }
      h.key("c")

      assert_equal 0, h.app.log.size

      h.key(:escape)
      refute_predicate h, :running?
    end
  end
end
