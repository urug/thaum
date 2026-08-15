# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/scheduler"

# Drives the shipped example through the harness so it can't rot: every
# timer in it must actually fire on tick dispatch.
class TestSchedulerExample < Minitest::Test
  def test_countdown_reaches_liftoff_and_stops_counting
    Thaum::Test::Harness.run(SchedulerApp.new, cols: 40, rows: 6) do |h|
      4.times { h.tick(delta: 1.0) }

      assert_includes h.text, "T-minus 1"

      h.tick(delta: 1.0)

      assert_includes h.text, "liftoff"
      refute_includes h.text, "T-minus"

      # The timer cancelled itself, so remaining can't go negative.
      3.times { h.tick(delta: 1.0) }

      assert_includes h.text, "liftoff"
    end
  end

  def test_countdown_holds_together_under_ragged_deltas
    Thaum::Test::Harness.run(SchedulerApp.new, cols: 40, rows: 6) do |h|
      10.times { h.tick(delta: 0.5) }

      assert_includes h.text, "liftoff", "half-second ticks must reach zero at the same wall time"
    end
  end

  def test_app_after_timer_fires_once
    Thaum::Test::Harness.run(SchedulerApp.new, cols: 40, rows: 6) do |h|
      h.tick(delta: 1.0)

      assert_includes h.text, "status: arming"

      h.tick(delta: 1.0)

      assert_includes h.text, "status: armed"
    end
  end

  def test_app_every_timer_updates_the_elapsed_clock
    Thaum::Test::Harness.run(SchedulerApp.new, cols: 40, rows: 6) do |h|
      3.times { h.tick(delta: 1.0) }

      assert_includes h.text, "elapsed 3s"
    end
  end

  def test_blinker_toggles_and_can_be_cancelled
    Thaum::Test::Harness.run(SchedulerApp.new, cols: 40, rows: 6) do |h|
      h.tick(delta: 0.5)

      refute_includes h.text, "█", "the caret is dark after one toggle"

      h.key("c")
      h.tick(delta: 0.5)
      h.tick(delta: 0.5)

      assert_includes h.text, "█", "cancelling restores the lit caret and stops toggling"
    end
  end
end
