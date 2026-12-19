# frozen_string_literal: true

require "test_helper"
require "timeout"

class TestInputReader < Minitest::Test
  # Delivers predefined byte chunks, then raises EOFError.
  # wait_readable returns true iff more chunks remain (simulates data ready / timeout).
  class FakeIO
    def initialize(*chunks)
      @chunks = chunks.dup
      @mutex = Mutex.new
    end

    def readpartial(_n)
      @mutex.synchronize do
        raise EOFError if @chunks.empty?

        @chunks.shift
      end
    end

    def wait_readable(_timeout)
      @mutex.synchronize { !@chunks.empty? }
    end
  end

  def setup
    @queue = Thread::Queue.new
  end

  def teardown
    @reader&.stop
  end

  # Drain the queue after the reader thread has finished.
  def drain
    events = []
    events << @queue.pop until @queue.empty?
    events
  end

  def test_pushes_event_for_printable_char
    @reader = Thaum::Input::Reader.new(input: FakeIO.new("a"), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal [Thaum::KeyEvent.new(key: "a")], drain
  end

  def test_pushes_multiple_events_from_one_chunk
    @reader = Thaum::Input::Reader.new(input: FakeIO.new("hi"), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal [Thaum::KeyEvent.new(key: "h"), Thaum::KeyEvent.new(key: "i")], drain
  end

  def test_escape_sequence_in_single_chunk
    @reader = Thaum::Input::Reader.new(input: FakeIO.new("\e[A"), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal [Thaum::KeyEvent.new(key: :up)], drain
  end

  def test_bare_escape_when_wait_readable_times_out
    # FakeIO has no more chunks after "\e", so wait_readable returns false → bare escape
    @reader = Thaum::Input::Reader.new(input: FakeIO.new("\e"), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal [Thaum::KeyEvent.new(key: :escape)], drain
  end

  def test_escape_sequence_split_across_chunks
    # "\e" arrives first; wait_readable returns true; "[A" arrives next
    @reader = Thaum::Input::Reader.new(input: FakeIO.new("\e", "[A"), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal [Thaum::KeyEvent.new(key: :up)], drain
  end

  def test_multiple_chunks_produce_events_in_order
    @reader = Thaum::Input::Reader.new(input: FakeIO.new("a", "b", "c"), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal [
      Thaum::KeyEvent.new(key: "a"),
      Thaum::KeyEvent.new(key: "b"),
      Thaum::KeyEvent.new(key: "c")
    ], drain
  end

  def test_stop_joins_thread
    @reader = Thaum::Input::Reader.new(input: FakeIO.new("x"), queue: @queue)
    @reader.start
    @reader.stop
    refute @reader.alive?
  end

  def test_stop_returns_quickly_when_blocked_on_read
    # Reader thread blocks in readpartial on an empty pipe with no incoming data.
    # stop must interrupt the blocked read rather than wait out the join timeout.
    read_io, write_io = IO.pipe
    @reader = Thaum::Input::Reader.new(input: read_io, queue: @queue)
    @reader.start
    sleep 0.05 # let the thread enter the blocking read

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    @reader.stop
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    assert_operator elapsed, :<, 0.2, "stop should return quickly, took #{elapsed}s"
    refute @reader.alive?
  ensure
    read_io&.close
    write_io&.close
  end

  def test_csi_sequence_split_mid_body_across_chunks_emits_one_event
    # The chunk boundary falls inside the CSI body: "\e[1;5" then "H".
    # Without coalescing, the parser would see an incomplete CSI (stray
    # :escape) followed by mis-parsed ground keys. read_chunk must extend
    # the read because the first chunk ends mid-sequence.
    @reader = Thaum::Input::Reader.new(input: FakeIO.new("\e[1;5", "H"), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal [Thaum::KeyEvent.new(key: :home, ctrl: true)], drain
  end

  def test_ss3_sequence_split_across_chunks_emits_one_event
    # "\eO" then "P" — SS3 needs one more byte after \eO to terminate.
    @reader = Thaum::Input::Reader.new(input: FakeIO.new("\eO", "P"), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal [Thaum::KeyEvent.new(key: :f1)], drain
  end

  def test_sgr_mouse_sequence_split_across_chunks_emits_one_event
    # "\e[<0;10;5" then "M" — SGR mouse terminates on M/m.
    @reader = Thaum::Input::Reader.new(input: FakeIO.new("\e[<0;10;5", "M"), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal(
      [Thaum::MouseEvent.new(button: :left, action: :press, abs_x: 9, abs_y: 4)],
      drain
    )
  end

  def test_real_pipe_csi_split_across_reads_emits_one_event
    # Real IO.pipe: write the head of a CSI sequence, let the reader consume
    # it and start its extend-wait, then deliver the final byte. The reader
    # must coalesce them into a single KeyEvent rather than :escape + garbage.
    r, w = IO.pipe
    @reader = Thaum::Input::Reader.new(input: r, queue: @queue)
    @reader.start
    w.write("\e[1;5")
    sleep 0.01 # let the reader hit its wait_readable extend loop
    w.write("H")
    w.close # EOF unblocks the reader thread so stop can join it
    @reader.stop
    r.close
    assert_equal [Thaum::KeyEvent.new(key: :home, ctrl: true)], drain
  end

  def test_real_pipe_bare_escape_resolves_to_escape
    # A genuine bare ESC keypress: nothing else follows, so the extend loop's
    # wait_readable must time out and yield a single :escape.
    r, w = IO.pipe
    @reader = Thaum::Input::Reader.new(input: r, queue: @queue)
    @reader.start
    w.write("\e")
    sleep Thaum::Input::Reader::ESCAPE_TIMEOUT * 3 # outlast the extend timeout
    w.close
    @reader.stop
    r.close
    assert_equal [Thaum::KeyEvent.new(key: :escape)], drain
  end

  def test_real_pipe_unrecognized_sequences_do_not_emit_escape
    r, w = IO.pipe
    @reader = Thaum::Input::Reader.new(input: r, queue: @queue)
    @reader.start
    w.write("\e[97;5u\e[a\e[25~\eOu\e[[Ax")
    w.close
    @reader.stop
    r.close
    assert_equal [Thaum::KeyEvent.new(key: "x")], drain
  end

  def test_osc_reply_split_across_chunks_is_consumed
    @reader = Thaum::Input::Reader.new(input: FakeIO.new("\e]11;rgb:00", "00/0000/0000\e", "\\x"), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal [Thaum::KeyEvent.new(key: "x")], drain
  end

  def test_linux_console_function_key_split_across_chunks_is_consumed
    @reader = Thaum::Input::Reader.new(input: FakeIO.new("\e[[", "Ax"), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal [Thaum::KeyEvent.new(key: "x")], drain
  end

  def test_bracketed_paste_end_marker_split_across_chunks_emits_one_event
    # The closing \e[201~ marker is split: "...lo\e[20" then "1~". The marker
    # head ends mid-CSI, so read_chunk extends and the parser sees a complete
    # terminator instead of swallowing the partial marker into the paste body.
    @reader = Thaum::Input::Reader.new(input: FakeIO.new("\e[200~hel", "lo\e[20", "1~"), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal [Thaum::PasteEvent.new(text: "hello")], drain
  end

  def test_real_pipe_unterminated_paste_ends_after_idle_timeout
    # A terminal that sends \e[200~ and never \e[201~ must not trap input in
    # paste mode: in raw mode Ctrl-C is just \x03, and inside a paste it would
    # be swallowed as text, so the user could never quit.
    r, w = IO.pipe
    @reader = Thaum::Input::Reader.new(input: r, queue: @queue, paste_idle_timeout: 0.05)
    @reader.start
    w.write("\e[200~abc")
    pasted = Timeout.timeout(2) { @queue.pop } # the idle timeout has fired once this arrives
    w.write("\x03")
    sleep 0.05
    w.close
    @reader.stop
    r.close
    assert_equal [Thaum::PasteEvent.new(text: "abc"), Thaum::KeyEvent.new(key: "c", ctrl: true)], [pasted, *drain]
  end

  def test_real_pipe_open_paste_is_flushed_at_eof
    r, w = IO.pipe
    @reader = Thaum::Input::Reader.new(input: r, queue: @queue)
    @reader.start
    w.write("\e[200~abc")
    w.close
    @reader.stop
    r.close
    assert_equal [Thaum::PasteEvent.new(text: "abc")], drain
  end

  def test_bracketed_paste_split_across_chunks_emits_one_event
    # "\e[200~hel" in chunk 1, "lo\e[201~" in chunk 2 — the stateful parser
    # must accumulate across reads and emit one PasteEvent at the end.
    @reader = Thaum::Input::Reader.new(input: FakeIO.new("\e[200~hel", "lo\e[201~"), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal [Thaum::PasteEvent.new(text: "hello")], drain
  end

  def test_utf8_char_split_across_chunks_emits_one_event
    # "h\xC3" then "\xA9": the chunk boundary falls inside "é". read_chunk
    # must extend so the parser sees the whole sequence.
    @reader = Thaum::Input::Reader.new(input: FakeIO.new("h\xC3".b, "\xA9".b), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal [Thaum::KeyEvent.new(key: "h"), Thaum::KeyEvent.new(key: "é")], drain
  end

  def test_utf8_char_split_after_complete_escape_sequence_emits_one_event
    # The trailing partial char follows a complete CSI, so the escape check
    # alone would not extend.
    @reader = Thaum::Input::Reader.new(input: FakeIO.new("\e[A\xF0\x9F".b, "\x99\x82".b), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal [Thaum::KeyEvent.new(key: :up), Thaum::KeyEvent.new(key: "🙂")], drain
  end

  def test_alt_utf8_char_split_after_lead_byte_emits_one_event
    @reader = Thaum::Input::Reader.new(input: FakeIO.new("\e\xC3".b, "\xA9".b), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal [Thaum::KeyEvent.new(key: "é", alt: true)], drain
  end

  def test_real_pipe_utf8_split_across_reads_emits_one_event
    r, w = IO.pipe
    @reader = Thaum::Input::Reader.new(input: r, queue: @queue)
    @reader.start
    w.write("\xE6\x97".b)
    sleep 0.01 # let the reader hit its wait_readable extend loop
    w.write("\xA5".b)
    w.close
    @reader.stop
    r.close
    assert_equal [Thaum::KeyEvent.new(key: "日")], drain
  end

  def test_utf8_char_still_split_after_extends_run_out_is_carried_to_next_read
    # Every chunk ends mid-character, so read_chunk exhausts
    # MAX_ESCAPE_EXTENDS with a partial "日" still at the tail. Those bytes
    # must be carried into the next read, not parsed (and dropped) now.
    chunks = ["a\xE6".b, "\x97".b, "\xA5\xE6".b, "\x97".b, "\xA5\xE6".b, "\x97\xA5".b]
    @reader = Thaum::Input::Reader.new(input: FakeIO.new(*chunks), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal [Thaum::KeyEvent.new(key: "a")] + Array.new(3) { Thaum::KeyEvent.new(key: "日") }, drain
  end

  def test_alt_prefix_is_carried_with_a_partial_char_after_extends_run_out
    chunks = ["x\xE6".b, "\x97".b, "\xA5\xE6".b, "\x97".b, "\xA5\e\xC3".b, "\xA9".b]
    @reader = Thaum::Input::Reader.new(input: FakeIO.new(*chunks), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal [Thaum::KeyEvent.new(key: "x"), Thaum::KeyEvent.new(key: "日"),
                  Thaum::KeyEvent.new(key: "日"), Thaum::KeyEvent.new(key: "é", alt: true)], drain
  end
  MOUSE_MOVE = Thaum::MouseEvent.new(button: nil, action: :move, abs_x: 9, abs_y: 4)

  def test_escape_sequence_still_split_after_extends_run_out_is_carried_to_next_read
    # Every chunk ends mid-sequence, so read_chunk exhausts MAX_ESCAPE_EXTENDS
    # with "\e[<35" still at the tail. It must be carried into the next read,
    # not parsed now, or the rest (";10;5M") decodes as typed keys.
    chunks = ["\e[<35;10;5", "M\e[<35;1", "0;5M\e[<35", ";10;5M\e[<", "35;10;5M\e[<35", ";10;5M"]
    @reader = Thaum::Input::Reader.new(input: FakeIO.new(*chunks), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal Array.new(5, MOUSE_MOVE), drain
  end

  def test_esc_still_split_off_its_sequence_after_extends_run_out_is_carried_to_next_read
    # The cap lands right after an ESC with the rest of its sequence still to
    # come: that ESC must be carried, not parsed as an Escape keypress.
    chunks = ["\e[<35;10;5M\e", "[<35;10;5M\e", "[<35;10;5M\e", "[<35;10;5M\e", "[<35;10;5M\e", "[<35;10;5M"]
    @reader = Thaum::Input::Reader.new(input: FakeIO.new(*chunks), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal Array.new(6, MOUSE_MOVE), drain
  end

  def test_alt_prefix_is_carried_with_an_escape_sequence_after_extends_run_out
    # The cap lands after "\e\e[": both ESCs are carried, so the next read
    # completes Alt-Up instead of leaving a stray Escape and a plain Up.
    chunks = ["\e[", "A\e[", "A\e[", "A\e[", "A\e\e[", "A"]
    @reader = Thaum::Input::Reader.new(input: FakeIO.new(*chunks), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal Array.new(4, Thaum::KeyEvent.new(key: :up)) + [Thaum::KeyEvent.new(key: :up, alt: true)], drain
  end

  def test_osc_split_inside_its_terminator_after_extends_run_out_is_carried_whole
    # The cap lands between the ESC and the "\\" of the OSC's ST terminator:
    # the whole OSC is carried, so its body isn't parsed as typed keys.
    chunks = ["\e[", "A\e[", "A\e[", "A\e[", "A\e]11;rgb:0000/0000/0000\e", "\\x"]
    @reader = Thaum::Input::Reader.new(input: FakeIO.new(*chunks), queue: @queue)
    @reader.start
    @reader.stop
    assert_equal Array.new(4, Thaum::KeyEvent.new(key: :up)) + [Thaum::KeyEvent.new(key: "x")], drain
  end

  def test_real_pipe_mouse_burst_past_the_read_cap_emits_only_mouse_events
    r, w = IO.pipe
    w.write("\e[<35;10;5M" * 700) # 7700 bytes: more than one capped read_chunk
    w.close
    @reader = Thaum::Input::Reader.new(input: r, queue: @queue)
    @reader.start
    @reader.stop
    r.close
    assert_equal Array.new(700, MOUSE_MOVE), drain
  end

  # Like FakeIO, but once the chunks run out the input stays open: readpartial
  # blocks instead of raising EOFError, as a terminal does between keypresses.
  class OpenFakeIO < FakeIO
    def readpartial(n)
      sleep while @mutex.synchronize { @chunks.empty? }
      super
    end
  end

  def test_bare_escape_at_the_tail_after_extends_run_out_resolves_to_escape
    # The extends run out on a lone ESC with nothing more to read: a real
    # keypress, so it must be parsed now, not carried into a read that blocks
    # until the next key.
    chunks = ["\e[", "A\e[", "A\e[", "A\e[", "A\e"]
    @reader = Thaum::Input::Reader.new(input: OpenFakeIO.new(*chunks), queue: @queue)
    @reader.start
    events = Timeout.timeout(2) { Array.new(5) { @queue.pop } }
    assert_equal Array.new(4, Thaum::KeyEvent.new(key: :up)) + [Thaum::KeyEvent.new(key: :escape)], events
  end

  def test_carried_escape_tail_is_bounded
    # An unterminated OSC that keeps growing past the cap is parsed, not
    # carried forever.
    body = "a" * Thaum::Input::Reader::MAX_ESCAPE_CARRY
    chunks = ["\e]11;", body, body, body, body, "a", "\a"]
    reader = Thaum::Input::Reader.new(input: FakeIO.new(*chunks), queue: @queue)
    reader.send(:read_chunk)
    assert_empty reader.instance_variable_get(:@carry)
  end
end
