# frozen_string_literal: true

module Thaum
  module Input
    # Decodes ground-state input — anything outside an escape sequence — into
    # KeyEvents: C0 controls, printable ASCII, and multibyte UTF-8 characters.
    # Parser uses it for plain and Alt-prefixed keys; Reader uses
    # incomplete_utf8_tail? so a read never splits a character.
    module GroundKeys
      NUL = 0x00    # Ctrl-Space (also Ctrl-@)
      BS = 0x08     # Backspace
      TAB = 0x09    # Tab
      LF = 0x0a     # Line feed
      CR = 0x0d     # Carriage return
      DEL = 0x7f    # Delete
      CTRL_START = 0x01
      CTRL_END = 0x1a
      CTRL_PUNCT_START = 0x1c # Ctrl-\ ] ^ _ (FS, GS, RS, US)
      CTRL_PUNCT_END = 0x1f
      PRINTABLE_START = 0x20
      PRINTABLE_END = 0x7e
      MAX_UTF8_SEQUENCE = 4
      NAMED = { CR => :enter, LF => :enter, TAB => :tab, DEL => :backspace, BS => :backspace }.freeze

      module_function

      # Returns [KeyEvent or nil, bytes_consumed] for the key at byte offset i.
      # nil means the byte maps to no key (ESC is the caller's job; invalid
      # UTF-8 drops one byte so parsing resyncs on the next).
      def decode_at(input, i)
        byte = input.getbyte(i)
        return [ascii_key(byte), 1] if byte < 0x80

        char, consumed = utf8_char_at(input, i)
        [char && KeyEvent.new(key: char), consumed]
      end

      def ascii_key(byte)
        return KeyEvent.new(key: NAMED[byte]) if NAMED.key?(byte)

        case byte
        when NUL then KeyEvent.new(key: " ", ctrl: true)
        when CTRL_START..CTRL_END then KeyEvent.new(key: (byte + 96).chr, ctrl: true)
        when CTRL_PUNCT_START..CTRL_PUNCT_END then KeyEvent.new(key: (byte + 64).chr, ctrl: true)
        when PRINTABLE_START..PRINTABLE_END then KeyEvent.new(key: byte.chr)
        end
      end

      # Decodes the multibyte character starting at byte offset i. Returns
      # [char, bytesize] with char UTF-8 encoded, or [nil, 1] when the bytes
      # there are not a complete, valid sequence (stray continuation, bad lead,
      # overlong, surrogate, truncated).
      def utf8_char_at(bytes, i)
        len = utf8_sequence_length(bytes.getbyte(i))
        return [nil, 1] unless len

        char = bytes.byteslice(i, len).force_encoding(Encoding::UTF_8)
        char.bytesize == len && char.valid_encoding? ? [char, len] : [nil, 1]
      end

      # Expected sequence length for a UTF-8 lead byte, or nil when the byte
      # cannot start a multibyte sequence (continuation bytes 0x80–0xBF and the
      # never-valid 0xC0, 0xC1, 0xF5–0xFF).
      def utf8_sequence_length(byte)
        case byte
        when 0xC2..0xDF then 2
        when 0xE0..0xEF then 3
        when 0xF0..0xF4 then 4
        end
      end

      # True when `bytes` ends partway through a multibyte character.
      def incomplete_utf8_tail?(bytes) = !incomplete_utf8_start(bytes).nil?

      # Byte offset of a lead byte within the last few bytes whose sequence
      # runs past the end of `bytes`, or nil when the tail is complete.
      def incomplete_utf8_start(bytes)
        size = bytes.bytesize
        floor = [size - (MAX_UTF8_SEQUENCE - 1), 0].max
        (size - 1).downto(floor) do |i|
          byte = bytes.getbyte(i)
          next if byte.between?(0x80, 0xBF) # continuation — keep looking for its lead

          len = utf8_sequence_length(byte)
          return len && i + len > size ? i : nil
        end
        nil
      end
    end
  end
end
