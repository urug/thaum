# frozen_string_literal: true

require "test_helper"
require "thaum/test"

class TestRuntime < Minitest::Test
  class Probe
    include Thaum::App

    attr_reader :keys

    def initialize = @keys = []

    def partition
      vertical { region(height: :fill) { @text ||= Thaum::Text.new(content: "hi") } }
    end

    def on_key(event)
      @keys << event.key
      request_render
    end
  end

  def build
    app   = Probe.new
    queue = Thread::Queue.new
    rt = Thaum::Runtime.new(
      app:, queue:,
      terminal: Thaum::Test::FakeTerminal.new(cols: 20, rows: 5),
      renderer: (@rend = Thaum::Test::CapturingRenderer.new),
      cols: 20, rows: 5
    )
    [app, queue, rt]
  end

  def test_start_mounts_and_paints_once
    _app, _queue, rt = build
    rt.start
    assert_equal 1, @rend.frames
    assert_includes @rend.buffer.to_text_snapshot, "hi"
  end

  def test_process_dispatches_then_repaints_when_dirty
    app, _queue, rt = build
    rt.start
    rt.process(Thaum::KeyEvent.new(key: "a"))
    assert_equal ["a"], app.keys
    assert_equal 2, @rend.frames # initial paint + repaint
  end

  def test_drain_processes_all_queued_events_fifo
    app, queue, rt = build
    rt.start
    queue.push(Thaum::KeyEvent.new(key: "a"))
    queue.push(Thaum::KeyEvent.new(key: "b"))
    rt.drain
    assert_equal %w[a b], app.keys
  end
end
