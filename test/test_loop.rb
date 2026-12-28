# frozen_string_literal: true

require "test_helper"
require "thaum/test"

class TestLoop < Minitest::Test
  class Probe
    include Thaum::App

    attr_reader :keys

    def initialize = @keys = []

    def partition
      vertical { region(height: :fill) { @text ||= Thaum::Text.new(content: "hi") } }
    end

    def on_key(event)
      @keys << event.key
      request_redraw
    end
  end

  def build
    app   = Probe.new
    queue = Thread::Queue.new
    rt = Thaum::Runtime::Loop.new(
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
    assert_equal 2, @rend.frames # the first frame, then one more
  end

  def test_app_copy_to_clipboard_writes_through_the_runtime_terminal
    app   = Probe.new
    term  = Thaum::Test::FakeTerminal.new(cols: 20, rows: 5)
    rt = Thaum::Runtime::Loop.new(app:, queue: Thread::Queue.new, terminal: term,
                                  renderer: Thaum::Test::CapturingRenderer.new, cols: 20, rows: 5)
    refute app.copy_to_clipboard("early"), "no terminal before start"

    rt.start
    assert app.copy_to_clipboard("hi")
    assert_equal ["hi"], term.clipboard_writes
  end

  # OSC 52 gives no answer, so true only says the sequence went out.
  def test_app_copy_to_clipboard_warns_on_a_large_payload_and_still_sends
    app  = Probe.new
    term = Thaum::Test::FakeTerminal.new(cols: 20, rows: 5)
    Thaum::Runtime::Loop.new(app:, queue: Thread::Queue.new, terminal: term,
                             renderer: Thaum::Test::CapturingRenderer.new, cols: 20, rows: 5).start
    fits = "a" * (Thaum::App::CLIPBOARD_WARN_BYTES / 4 * 3)
    over = "#{fits}a"

    quiet = capture_io { assert app.copy_to_clipboard(fits) }.last
    assert_empty quiet
    err = capture_io { assert app.copy_to_clipboard(over) }.last
    assert_includes err, "[Thaum]"
    assert_includes err, "copy_to_clipboard"
    assert_equal [fits, over], term.clipboard_writes
  end

  def test_drain_processes_all_queued_events_fifo
    app, queue, rt = build
    rt.start
    queue.push(Thaum::KeyEvent.new(key: "a"))
    queue.push(Thaum::KeyEvent.new(key: "b"))
    rt.drain
    assert_equal %w[a b], app.keys
  end

  # Terminal#setup on resume re-enters the alt screen, which clears it. The
  # first frame after resume must repaint every cell, not diff against the
  # pre-suspend frame the terminal no longer shows.
  def test_first_paint_after_resume_is_a_full_redraw
    out   = StringIO.new
    app   = Probe.new
    queue = Thread::Queue.new
    rt = Thaum::Runtime::Loop.new(
      app:, queue:,
      terminal: Thaum::Test::FakeTerminal.new(cols: 20, rows: 5),
      renderer: Thaum::Rendering::Renderer.new(output: out),
      cols: 20, rows: 5
    )
    rt.start
    assert_includes out.string, "hi"

    out.truncate(0)
    out.rewind
    queue.push(:resume)
    with_process_kill_stubbed { rt.process(:suspend) }
    rt.process(Thaum::KeyEvent.new(key: "a"))

    assert_includes out.string, "hi", "resume frame must repaint unchanged cells"
  end

  private

  def with_process_kill_stubbed
    prev_tstp = Signal.trap("TSTP", "DEFAULT")
    Process.singleton_class.send(:alias_method, :__orig_kill, :kill)
    Process.singleton_class.send(:define_method, :kill) { |_sig, _pid| nil }
    yield
  ensure
    Process.singleton_class.send(:remove_method, :kill)
    Process.singleton_class.send(:alias_method, :kill, :__orig_kill)
    Process.singleton_class.send(:remove_method, :__orig_kill)
    Signal.trap("TSTP", prev_tstp)
  end
end
