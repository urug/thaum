# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require "minitest/mock"

class TestHarness < Minitest::Test
  class CounterApp
    include Thaum::App

    attr_reader :count

    def initialize = @count = 0

    def partition
      vertical { region(height: :fill) { @label ||= Thaum::Text.new(content: "0") } }
    end

    def on_key(event)
      case event.key
      when "+"
        @count += 1
        @label.content = @count.to_s
        request_redraw
      when :escape then quit
      end
    end
  end

  def test_key_updates_state_and_buffer
    Thaum::Test::Harness.run(CounterApp.new, cols: 10, rows: 3) do |h|
      h.key("+")
      h.key("+")
      assert_equal 2, h.app.count
      assert_includes h.text, "2"
    end
  end

  def test_type_sends_one_key_per_char
    Thaum::Test::Harness.run(CounterApp.new) do |h|
      h.type("++")
      assert_equal 2, h.app.count
    end
  end

  def test_escape_quits
    Thaum::Test::Harness.run(CounterApp.new) do |h|
      assert h.running?
      h.key(:escape)
      refute h.running?
    end
  end

  def test_tick_without_on_tick_does_not_repaint
    Thaum::Test::Harness.run(CounterApp.new) do |h|
      h.tick           # flush any residual dirty from start
      before = h.frames
      h.tick           # TickEvent opts out of auto-dirty; CounterApp has no on_tick
      assert_equal before, h.frames
    end
  end

  # Ctrl-Z in the harness simulates suspend + resume (terminal torn down and
  # set up again, every cell redrawn) without signalling the test process.
  def test_ctrl_z_simulates_suspend_and_resume_without_stopping_the_process
    kills = []
    Process.stub(:kill, ->(*args) { kills << args }) do
      Thaum::Test::Harness.run(CounterApp.new) do |h|
        before = h.frames
        h.key("z", ctrl: true)
        assert_empty kills
        assert_equal 1, h.suspensions
        assert_equal before + 1, h.frames
        assert h.running?
      end
    end
  end

  class FailingAction
    include Thaum::Action

    def explode = raise("kaboom")
  end

  class FailingActionApp < CounterApp
    def on_key(_event)
      FailingAction.explode
      @count += 1
    end
  end

  # As in production: the Action's error is reported under its own name and
  # the handler that started it carries on.
  def test_failing_action_is_reported_without_interrupting_the_handler
    app = FailingActionApp.new
    err = capture_io { Thaum::Test::Harness.run(app) { |h| h.key("x") } }.last

    assert_match(/unhandled exception in TestHarness::FailingAction#explode: RuntimeError: kaboom/, err)
    assert_equal 1, app.count
  end

  def test_close_restores_action_globals
    h = Thaum::Test::Harness.new(CounterApp.new)
    h.close
    assert_nil Thaum::Action.queue
    assert_nil Thaum::Action.pool
  end

  class StartFails
    include Thaum::App

    def partition = vertical { region(height: 1) { nil } }
    def thaum_validate_focus_order_tree = raise(Thaum::FocusOrderError, "bad")
  end

  def test_a_start_that_raises_restores_action_globals
    before = [Thaum::Action.queue, Thaum::Action.pool]
    assert_raises(Thaum::FocusOrderError) { Thaum::Test::Harness.run(StartFails.new) { nil } }

    assert_equal before, [Thaum::Action.queue, Thaum::Action.pool]
  end

  def test_failed_assertion_reports_steps_and_screen
    error = assert_raises(Minitest::Assertion) do
      Thaum::Test::Harness.run(CounterApp.new, cols: 10, rows: 2) do |h|
        h.type("++")
        h.key("x", ctrl: true)
        h.mouse(action: :press, button: :left, x: 3, y: 1)
        h.paste("hi")
        h.tick(delta: 0.25)
        h.resize(12, 3)
        assert_equal 3, h.app.count, "count is off"
      end
    end

    message = error.message
    assert_match(/count is off/, message)
    assert_includes message, <<~STEPS
      Steps (6):
        1. type "++"
        2. key "x" ctrl
        3. mouse press left at (3, 1)
        4. paste "hi"
        5. tick 0.25 (t=0.25)
        6. resize 12x3
    STEPS
    assert_includes message, "Screen (12x3):\n2"
  end

  def test_skip_is_not_annotated
    error = assert_raises(Minitest::Skip) do
      Thaum::Test::Harness.run(CounterApp.new) do |h|
        h.key("+")
        skip "not yet"
      end
    end
    assert_equal "not yet", error.message
  end

  def test_other_errors_are_not_annotated
    error = assert_raises(ArgumentError) do
      Thaum::Test::Harness.run(CounterApp.new) do |h|
        h.key("+")
        raise ArgumentError, "boom"
      end
    end
    assert_equal "boom", error.message
  end

  def test_step_log_lists_inputs_for_manual_harnesses
    h = Thaum::Test::Harness.new(CounterApp.new, cols: 10, rows: 2)
    h.key(:escape)
    assert_equal ["key :escape"], h.steps
  ensure
    h&.close
  end

  def test_failure_report_lists_only_the_latest_steps
    h = Thaum::Test::Harness.new(CounterApp.new, cols: 10, rows: 2)
    (Thaum::Test::Harness::REPORTED_STEPS + 2).times { h.key("+") }
    report = h.failure_report
    assert_includes report, "Steps (52):\n  (2 earlier steps not shown)\n  3. key \"+\"\n"
    assert_includes report, "  52. key \"+\"\nScreen (10x2):"
    refute_includes report, "  2. key"
  ensure
    h&.close
  end
end
