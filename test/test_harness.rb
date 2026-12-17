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
        request_render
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
  # set up again, full repaint) without signalling the test process.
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
end
