# frozen_string_literal: true

module Thaum
  module Input
    # Reads raw bytes from an input stream in a background thread and pushes KeyEvents onto a queue.
    class Reader
      ESCAPE_TIMEOUT = 0.05 # seconds to wait after a bare \e before treating it as Escape
      MAX_ESCAPE_EXTENDS = 4 # cap extend reads so malformed input can't hang the reader
      # Longest escape-sequence tail carried into the next read once the extends
      # run out. A longer tail is parsed as is, so malformed input can't grow it.
      MAX_ESCAPE_CARRY = 256
      # Seconds of silence after which an open bracketed paste is ended without
      # its \e[201~. See #run.
      PASTE_IDLE_TIMEOUT = 1.0

      ESC = "\e"
      CSI_INTRO   = 0x5b  # '[' — Control Sequence Introducer
      SS3_INTRO   = 0x4f  # 'O' — Single Shift 3
      OSC_INTRO   = 0x5d  # ']' — Operating System Command
      SGR_MOUSE_MARKER = 0x3c # '<' — SGR mouse introducer
      CSI_FINAL_RANGE  = 0x40..0x7e # any byte in this range terminates a CSI
      SGR_MOUSE_FINAL  = [0x4d, 0x6d].freeze # 'M' / 'm' terminate an SGR mouse sequence
      # Requires the leading digit of a numbered OSC reply, so a plain Alt-] isn't delayed.
      UNTERMINATED_OSC = /\A\e\]\d[^\x00-\x1f]*\z/
      # Pushed onto the queue when reading fails for good; Runtime::Loop quits on it.
      INPUT_LOST = :input_lost

      def initialize(input:, queue:, parser: Parser.new, paste_idle_timeout: PASTE_IDLE_TIMEOUT)
        @input  = input
        @queue  = queue
        @parser = parser
        @paste_idle_timeout = paste_idle_timeout
        @thread = nil
        @carry  = "".b # partial escape sequence or UTF-8 character held back from the previous read
      end

      def start
        @thread = Thread.new { run }
      end

      def stop
        return unless @thread

        # Give the thread a moment to finish on its own (e.g. input already closed).
        # If it's still blocked in readpartial, interrupt it so stop doesn't wait out
        # the full join timeout (~1s) on every quit.
        @thread.kill unless @thread.join(0.1)
        @thread.join(1)
        @thread = nil
      end

      def alive?
        @thread&.alive? || false
      end

      private

      def run
        loop do
          if paste_idle?
            push(@parser.parse(take_carry) + @parser.end_paste)
            next
          end

          push(@parser.parse(read_chunk))
        end
      rescue IOError
        # input closed — deliver a paste still open at EOF, then exit cleanly
        push(@parser.parse(take_carry) + @parser.end_paste)
      rescue StandardError => e
        input_lost(e)
      end

      def push(events) = events.each { |event| @queue.push(event) }

      # Any other failure in the read loop ends input for good: a read error
      # (Errno::EIO when the terminal hangs up, Errno::EBADF when stdin is
      # closed underneath us) or a bug in parsing what was read.
      # Ctrl-C is a byte this thread would have turned into a quit, so tell
      # the run loop to quit rather than leave an app nobody can exit.
      # The warning goes first so it is written before the run loop quits and
      # teardown stops this thread, and it is guarded because stderr is often
      # the same terminal that just failed: the marker is queued regardless.
      def input_lost(error)
        Thaum.warn_internal("input reader stopped: #{Log.format_exception(error, redact: true)}", level: :error)
      rescue StandardError
        nil
      ensure
        @queue.push(INPUT_LOST)
      end

      # An open bracketed paste with no bytes for @paste_idle_timeout is ended
      # without its \e[201~. A terminal that never sends the terminator would
      # otherwise keep the parser in paste mode for good, and in raw mode Ctrl-C
      # (\x03) and Ctrl-Z (\x1a) are plain bytes it would swallow as paste text,
      # so the user could neither quit nor suspend.
      def paste_idle?
        @parser.paste_pending? && !@input.wait_readable(@paste_idle_timeout)
      end

      def take_carry
        carry = @carry
        @carry = "".b
        carry
      end

      def read_chunk
        bytes = @carry + @input.readpartial(1024)
        # The chunk may end in the middle of an escape sequence (a bare ESC, or
        # an in-progress CSI/SS3/mouse sequence whose final byte hasn't arrived)
        # or in the middle of a multibyte UTF-8 character. Extend the read while
        # that's the case and more bytes are available, bounded by MAX_ESCAPE_EXTENDS
        # so malformed input can't hang the reader.
        # A genuinely-bare ESC keypress resolves to :escape once wait_readable
        # times out (no more bytes) and we return what we have.
        extends = 0
        while pending?(bytes) && extends < MAX_ESCAPE_EXTENDS && @input.wait_readable(ESCAPE_TIMEOUT)
          bytes += @input.readpartial(1024)
          extends += 1
        end
        cut = (escape_carry_start(bytes) if extends == MAX_ESCAPE_EXTENDS) || partial_char_start(bytes)
        hold_back(bytes, cut)
      end

      # Keep bytes from `cut` on for the next read rather than letting the
      # parser drop them as an incomplete sequence.
      def hold_back(bytes, cut)
        @carry = "".b
        return bytes unless cut

        @carry = bytes.byteslice(cut, bytes.bytesize - cut)
        bytes.byteslice(0, cut)
      end

      # Where the extends ran out with an escape sequence still incomplete and
      # more bytes are on the way, the offset where that sequence starts.
      # Without this its head is dropped and the rest parses as typed keys. A
      # tail longer than MAX_ESCAPE_CARRY is not carried. Nor is one with
      # nothing after it: a bare ESC keypress must still resolve to :escape.
      def escape_carry_start(bytes)
        return unless pending_escape?(bytes)

        start = sequence_start(bytes, bytes.byterindex(ESC))
        return unless bytes.bytesize - start <= MAX_ESCAPE_CARRY

        start if @input.wait_readable(ESCAPE_TIMEOUT)
      end

      # The last ESC may belong to what comes before it: an Alt-prefix ESC
      # right before it (\e\e[A is Alt-Up), or, when it ends the bytes, the
      # unterminated OSC whose ST (\e\\) it begins. Start there instead.
      def sequence_start(bytes, esc)
        return esc if esc.zero?
        return esc - 1 if bytes.getbyte(esc - 1) == ESC.ord
        return esc unless esc == bytes.bytesize - 1

        osc = bytes.byterindex(ESC, esc - 1)
        osc && bytes.byteslice(osc, esc - osc).b.match?(UNTERMINATED_OSC) ? osc : esc
      end

      # Where a character is still split, the offset of its lead byte (or of an
      # Alt-prefix ESC right before it).
      def partial_char_start(bytes)
        cut = GroundKeys.incomplete_utf8_start(bytes)
        return unless cut

        cut.positive? && bytes.getbyte(cut - 1) == ESC.ord ? cut - 1 : cut
      end

      def pending?(bytes) = pending_escape?(bytes) || GroundKeys.incomplete_utf8_tail?(bytes)

      # True when `bytes` ends with an incomplete escape sequence — a trailing
      # ESC that the parser cannot yet dispatch as a complete sequence. Covers
      # the forms the parser recognizes: CSI (\e[ … final byte 0x40–0x7e,
      # with SGR mouse \e[< … terminated by M/m), SS3 (\eO needs one more byte),
      # OSC (\e] … BEL or ST), and a lone trailing ESC. A complete
      # bracketed-paste START (\e[200~) is NOT pending — paste accumulation is
      # handled statefully by the parser.
      def pending_escape?(bytes)
        esc = bytes.byterindex(ESC)
        return false if esc.nil?

        # A complete bracketed-paste START (\e[200~) is treated as a normal,
        # dispatchable CSI here (its '~' is a CSI final byte), so it is NOT
        # pending — the parser takes over paste accumulation statefully. A
        # *partial* marker (e.g. \e[2 / \e[200) is an incomplete CSI and stays
        # pending so we keep reading until the '~' arrives.
        tail = bytes.byteslice(esc, bytes.bytesize - esc)
        incomplete_escape_tail?(tail)
      end

      # `tail` starts at an ESC byte. Returns true if it is NOT yet a complete,
      # dispatchable escape sequence.
      def incomplete_escape_tail?(tail)
        return true if tail.bytesize == 1 # lone trailing ESC

        case tail.getbyte(1)
        when CSI_INTRO then incomplete_csi_tail?(tail)
        when SS3_INTRO then tail.bytesize < 3 # \eO needs exactly one more byte
        when OSC_INTRO then tail.b.match?(UNTERMINATED_OSC)
        else false # \e + ground key (Alt+key); a split multibyte key is caught by GroundKeys.incomplete_utf8_tail?
        end
      end

      # `tail` begins with \e[. SGR mouse (\e[<) terminates on M/m; a plain CSI
      # terminates on any byte in 0x40–0x7e. Incomplete until that final byte.
      def incomplete_csi_tail?(tail)
        return true if ["\e[", "\e[["].include?(tail) # "\e[[" is a Linux console F1-F5 missing its last byte

        sgr = tail.getbyte(2) == SGR_MOUSE_MARKER
        body_start = sgr ? 3 : 2
        body = tail.byteslice(body_start, tail.bytesize - body_start)
        body.each_byte.none? { |b| csi_final?(b, sgr: sgr) }
      end

      def csi_final?(byte, sgr:)
        sgr ? SGR_MOUSE_FINAL.include?(byte) : CSI_FINAL_RANGE.cover?(byte)
      end
    end
  end
end
