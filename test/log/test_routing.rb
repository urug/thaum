# frozen_string_literal: true

require "test_helper"

class TestLogRouting < Minitest::Test
  class RecordingSink
    attr_reader :lines

    def initialize = @lines = []
    def open = self
    def write(line) = (@lines << line) && nil
    def close = nil
  end

  def teardown
    Thaum::Log.sink = nil
  end

  # --- Thaum.log accessor ---

  def test_log_returns_a_memoized_logger
    assert_instance_of Thaum::Log::Logger, Thaum.log
    assert_same Thaum.log, Thaum.log
  end

  def test_log_tracks_the_current_sink_dynamically
    Thaum::Log.sink = (first = RecordingSink.new)
    Thaum.log.info("one")
    Thaum::Log.sink = (second = RecordingSink.new)
    Thaum.log.info("two")

    assert_match(/INFO  one\z/, first.lines.first)
    assert_match(/INFO  two\z/, second.lines.first)
  end

  # --- warn_internal ---

  def test_warn_internal_routes_to_sink_at_given_level_when_active
    Thaum::Log.sink = (sink = RecordingSink.new)
    Thaum.warn_internal("slow frame", level: :warn)

    assert_match(/WARN  slow frame\z/, sink.lines.first)
  end

  def test_warn_internal_falls_back_to_stderr_when_no_sink
    Thaum::Log.sink = nil
    out = capture_io { Thaum.warn_internal("no sink here", level: :error) }.last
    assert_match(/no sink here/, out)
  end

  def test_warn_internal_does_not_raise_when_sink_write_fails
    broken = Object.new
    def broken.write(_) = raise("disk full")
    Thaum::Log.sink = broken

    out = capture_io { Thaum.warn_internal("recovered", level: :error) }.last
    assert_match(/recovered/, out) # fell back to stderr instead of raising
  end

  # --- safe_invoke routing ---

  def test_safe_invoke_routes_handler_exception_to_sink_at_error
    Thaum::Log.sink = (sink = RecordingSink.new)
    Thaum.safe_invoke("App#on_mount") { raise "kaboom" }

    line = sink.lines.first
    assert_match(/ERROR  unhandled exception in App#on_mount: RuntimeError: kaboom/, line)
    assert_match(/\n    /, line) # backtrace folded into the same record
  end

  def test_safe_invoke_falls_back_to_stderr_without_sink
    Thaum::Log.sink = nil
    out = capture_io { Thaum.safe_invoke("App#on_mount") { raise "kaboom" } }.last
    assert_match(/unhandled exception in App#on_mount: RuntimeError: kaboom/, out)
  end

  def test_safe_invoke_keeps_quoted_values_out_of_the_log
    Thaum::Log.sink = (sink = RecordingSink.new)
    Thaum.safe_invoke("App#on_event") { Integer("hunter2") }

    expected = "unhandled exception in App#on_event: ArgumentError: invalid value for Integer(): String[7]\n"
    assert_includes sink.lines.first, expected
    refute_includes sink.lines.first, "hunter2"
  end

  def test_safe_invoke_keeps_quoted_values_off_stderr
    Thaum::Log.sink = nil
    err = capture_io { Thaum.safe_invoke("App#on_event") { {}.fetch("hunter2") } }.last

    assert_match(/\A\[Thaum\] unhandled exception in App#on_event: KeyError: key not found: String\[7\]$/, err)
    refute_includes err, "hunter2"
  end

  def test_safe_invoke_survives_a_message_with_invalid_utf8
    Thaum::Log.sink = (sink = RecordingSink.new)
    result = Thaum.safe_invoke("App#on_event") { raise String.new("bad \"\xFF\"", encoding: Encoding::UTF_8) }

    assert_nil result
    assert_includes sink.lines.first, "unhandled exception in App#on_event: RuntimeError: bad String[1]"
  end

  def test_an_app_logging_its_own_exception_gets_the_message_unchanged
    Thaum::Log.sink = (sink = RecordingSink.new)
    Thaum.log.error(ArgumentError.new('invalid value for Integer(): "hunter2"'))

    assert_includes sink.lines.first, "hunter2"
  end

  # --- emit-guard routing ---

  class TickSigil
    include Thaum::Sigil
  end

  class TickApp
    include Thaum::App

    attr_reader :sigil

    def initialize = @sigil = TickSigil.new
    def partition = vertical { region(height: :fill) { @sigil } }
    def on_event(_event); end
  end

  def test_emit_guard_warning_routes_to_sink_at_warn
    app = TickApp.new
    app.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24))
    app.thaum_wire_sigils

    Thaum::Log.sink = (sink = RecordingSink.new)
    app.sigil.emit(Thaum::TickEvent.new(time: 1.0, delta: 0.1))

    assert_match(/WARN  dropping Thaum::TickEvent/, sink.lines.first)
  end

  class TickOctagram
    include Thaum::Octagram

    def initialize(child:) = @child = child
    def partition = vertical { region(height: :fill) { @child } }
  end

  class TickOctagramApp
    include Thaum::App

    attr_reader :oct

    def initialize = @oct = TickOctagram.new(child: TickSigil.new)
    def partition = vertical { region(height: :fill) { @oct } }
    def on_event(_event); end
  end

  def test_octagram_emit_guard_warning_routes_to_sink_at_warn
    app = TickOctagramApp.new
    app.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24))
    app.thaum_wire_sigils

    Thaum::Log.sink = (sink = RecordingSink.new)
    _out, err = capture_io { app.oct.emit(Thaum::ResizeEvent.new(width: 80, height: 24)) }

    assert_match(/WARN  dropping Thaum::ResizeEvent from .*TickOctagram/, sink.lines.first)
    assert_empty err, "the warning goes to the log, not stderr behind the alternate screen"
  end

  # --- unhandled-event routing ---

  class PlainApp
    include Thaum::App
  end

  UnheardEvent = Data.define(:value)

  def test_unhandled_event_warning_routes_to_sink_at_warn
    Thaum::Log.sink = (sink = RecordingSink.new)
    _out, err = capture_io { PlainApp.new.on_event(UnheardEvent.new(value: 1)) }

    assert_match(/WARN  unhandled event: TestLogRouting::UnheardEvent /, sink.lines.first)
    assert_empty err, "the warning goes to the log, not stderr over the alternate screen"
  end

  def test_unhandled_event_warning_keeps_typed_text_out_of_the_log
    Thaum::Log.sink = (sink = RecordingSink.new)
    PlainApp.new.on_event(Thaum::TextArea::SubmittedEvent.new(value: "dear diary"))

    assert_match(/WARN  unhandled event: Thaum::TextArea::SubmittedEvent \(value: String\[10\]\)\z/, sink.lines.first)
    refute_includes sink.lines.first, "dear diary"
  end

  def test_unhandled_event_warning_keeps_typed_text_off_stderr
    Thaum::Log.sink = nil
    err = capture_io { PlainApp.new.on_event(Thaum::TextArea::CopiedEvent.new(text: "dear diary")) }.last

    assert_equal "[Thaum] unhandled event: Thaum::TextArea::CopiedEvent (text: String[10])\n", err
  end

  def test_unhandled_event_warning_falls_back_to_stderr_without_sink
    Thaum::Log.sink = nil
    err = capture_io { PlainApp.new.on_event(UnheardEvent.new(value: 1)) }.last

    assert_match(/\A\[Thaum\] unhandled event: TestLogRouting::UnheardEvent /, err)
  end
end
