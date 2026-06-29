# frozen_string_literal: true

require "test_helper"
require "thaum/test"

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

  def test_close_restores_action_globals
    h = Thaum::Test::Harness.new(CounterApp.new)
    h.close
    assert_nil Thaum::Action.queue
    assert_nil Thaum::Action.pool
  end
end
