# frozen_string_literal: true

module Thaum
  module Input
    # The body of one open bracketed paste, between \e[200~ and \e[201~.
    #
    # Bytes are accumulated as BINARY (chunk boundaries can split a multi-byte
    # character) and decoded once, as UTF-8 with invalid bytes scrubbed to
    # U+FFFD, when a PasteEvent is emitted.
    class PasteBuffer
      END_MARKER = "\e[201~"
      # Bounds the buffer. Once it reaches this many bytes its contents are
      # emitted as a PasteEvent, but the paste stays open: the rest arrives as
      # further PasteEvents, never as live keys, until \e[201~ closes it.
      MAX_BYTES = 1024 * 1024

      def initialize
        @buf = String.new(encoding: Encoding::BINARY)
        @flushed = false # an oversized flush already emitted part of this paste
      end

      # Buffer input from byte i on. Returns the index just past END_MARKER
      # once the paste closes (its final PasteEvent pushed onto events), or nil
      # when all of input was consumed and the paste is still open.
      #
      # The search starts END_MARKER.bytesize - 1 bytes back into what was
      # already buffered, so a marker split across reads (a slow link that
      # outlasts Reader's ESCAPE_TIMEOUT) is still found.
      def collect(input:, i:, events:)
        buffered = @buf.bytesize
        @buf << input.byteslice(i..).b
        end_idx = @buf.byteindex(END_MARKER, search_start(buffered))
        if end_idx
          close_at(end_idx, events)
          return i + end_idx + END_MARKER.bytesize - buffered
        end

        flush(events) if @buf.bytesize >= MAX_BYTES
        nil
      end

      # Emit whatever is still buffered. Nothing is emitted if an oversized
      # flush already sent it all; an empty paste that was never flushed still
      # yields PasteEvent("").
      def finish(events)
        emit(events) unless @flushed && @buf.empty?
      end

      private

      def search_start(buffered) = [buffered - END_MARKER.bytesize + 1, 0].max

      def close_at(end_idx, events)
        @buf = @buf.byteslice(0, end_idx)
        finish(events)
      end

      # Emit what is buffered so far. A tail that could be the start of
      # END_MARKER, or of a UTF-8 character, is kept so the next read can
      # complete it.
      def flush(events)
        keep = partial_marker_length
        if keep.zero?
          cut = GroundKeys.incomplete_utf8_start(@buf)
          keep = cut ? @buf.bytesize - cut : 0
        end
        tail = @buf.byteslice(@buf.bytesize - keep, keep)
        @buf = @buf.byteslice(0, @buf.bytesize - keep)
        emit(events)
        @buf = tail
        @flushed = true
      end

      # Length of the longest proper prefix of END_MARKER that the buffer ends with.
      def partial_marker_length
        (END_MARKER.bytesize - 1).downto(1).find { |n| @buf.end_with?(END_MARKER.byteslice(0, n)) } || 0
      end

      def emit(events)
        events << PasteEvent.new(text: @buf.dup.force_encoding(Encoding::UTF_8).scrub)
      end
    end
  end
end
