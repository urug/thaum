# frozen_string_literal: true

module Thaum
  module Input
    # Parses raw terminal input bytes into KeyEvent / PasteEvent objects.
    #
    # The parser is stateful: a paste payload that spans multiple parse()
    # calls (chunked reads from the Reader) is accumulated across calls
    # in a PasteBuffer and emitted once the closing \e[201~ marker arrives.
    # The class-level .parse helper makes a fresh instance for one-shot use.
    class Parser
      PASTE_START = "\e[200~"
      PASTE_END   = PasteBuffer::END_MARKER
      MAX_PASTE_BYTES = PasteBuffer::MAX_BYTES

      # Escape sequence byte codes
      ESC = 0x1b
      SGR_MOUSE_MARKER = 0x3c  # '<' for SGR mouse introducer
      SGR_MOUSE_PRESS = 0x4d   # 'M'
      SGR_MOUSE_RELEASE = 0x6d # 'm'
      CSI_FINAL_START = 0x40
      CSI_FINAL_END = 0x7e
      CSI_PARAMS = 0x20..0x3f  # parameter and intermediate bytes
      SGR_PARAMS = 0x30..0x3b  # digits, ':' and ';'
      LINUX_FKEY_MARKER = 0x5b # second '[' of the Linux console's \e[[A
      LINUX_FKEYS = 0x41..0x45 # 'A'-'E', F1-F5
      OSC_INTRO = 0x5d         # ']' for Operating System Command
      OSC_BODY = 0x20..0xff
      BEL = 0x07
      # SGR Cb bit for the extra buttons 8-11 (back, forward and so on). Their
      # low bits reuse 0-3, so read as left/middle/right they would click.
      SGR_EXTRA_BUTTONS = 128
      # Wheel codes in the low two Cb bits: 2 and 3 are horizontal scroll.
      WHEEL_BUTTONS = %i[wheel_up wheel_down wheel_left wheel_right].freeze
      # "1;" + modifier. Limited to the xterm modifier values because a cursor
      # position reply (\e[row;colR) shares its final byte with modified F3.
      KEY_MODIFIER_PARAMS = /\A1;([2-9]|1[0-6])\z/

      def self.parse(input) = new.parse(input)

      def initialize
        @paste = nil # PasteBuffer while a bracketed paste is open
      end

      def parse(input)
        events = []
        i = 0
        while i < input.bytesize
          if @paste
            i = collect_paste(input: input, i: i, events: events)
          elsif input.getbyte(i) == ESC
            i = parse_at_escape(input: input, i: i, events: events)
          else
            event, consumed = GroundKeys.decode_at(input, i)
            events << event if event
            i += consumed
          end
        end
        events
      end

      # True while a bracketed paste is open (\e[200~ seen, \e[201~ not yet).
      def paste_pending? = !@paste.nil?

      # Close an open paste without its \e[201~: emit whatever is buffered
      # (nothing, if an oversized flush already sent it all) and leave paste
      # mode, so the next bytes decode as keys again. A \e[201~ that turns up
      # later is dropped as a stray. Reader calls this when a paste goes
      # idle; the parser itself has no clock. Returns the events (possibly []).
      def end_paste
        return [] unless @paste

        events = []
        @paste.finish(events)
        @paste = nil
        events
      end

      private

      # Inside a paste. Returns the index to resume parsing from: just past
      # PASTE_END, or bytesize if the paste is still open.
      def collect_paste(input:, i:, events:)
        end_at = @paste.collect(input: input, i: i, events: events)
        return input.bytesize unless end_at

        @paste = nil
        end_at
      end

      # ESC at position i. Either paste-start, a stray paste-end (dropped: it
      # carries no key, and decoding it as :escape would let a paste dismiss
      # an overlay), or a normal escape sequence. Returns the next index.
      def parse_at_escape(input:, i:, events:)
        if input.byteslice(i, PASTE_START.bytesize) == PASTE_START
          @paste = PasteBuffer.new
          return i + PASTE_START.bytesize
        end
        return i + PASTE_END.bytesize if input.byteslice(i, PASTE_END.bytesize) == PASTE_END

        event, consumed = parse_escape_at(input: input, i: i)
        events << event if event
        i + consumed
      end

      # Returns [event or nil, bytes_consumed] starting from position i (the ESC
      # byte). nil means "consume silently": a sequence we don't decode must not
      # turn into :escape, which quits apps and dismisses overlays.
      def parse_escape_at(input:, i:)
        sequence = parse_sequence_at(input: input, i: i)
        return sequence if sequence
        return [KeyEvent.new(key: :escape), 1] if i + 1 >= input.bytesize

        # Alt + whatever the next ground key produces (possibly multibyte). That
        # includes Alt-[, Alt-O and Alt-] when no sequence follows them.
        event, consumed = GroundKeys.decode_at(input, i + 1)
        event ? [event.with(alt: true), 1 + consumed] : [KeyEvent.new(key: :escape), 1]
      end

      # nil when the bytes at i don't form a sequence.
      def parse_sequence_at(input:, i:)
        case input.getbyte(i + 1)
        when Seq::CSI_UP.getbyte(1) then parse_csi_at(input: input, i: i)   # Control Sequence Introducer (CSI): 0x5b [
        when Seq::SS3_UP.getbyte(1) then parse_ss3_at(input: input, i: i)   # Single Shift 3 (SS3): 0x4f O
        when OSC_INTRO then parse_osc_at(input: input, i: i)
        when ESC then parse_alt_sequence_at(input: input, i: i)
        end
      end

      # ESC ESC [ … / ESC ESC O …: Alt + special key, as rxvt and "Option as
      # Meta" terminals send it. A mouse report or paste marker is not a key, so
      # an ESC before one is a real Escape press that arrived in the same read.
      def parse_alt_sequence_at(input:, i:)
        start = i + 1
        return if [ESC, OSC_INTRO].include?(input.getbyte(start + 1)) || input.getbyte(start + 2) == SGR_MOUSE_MARKER
        return if [PASTE_START, PASTE_END].include?(input.byteslice(start, PASTE_START.bytesize))

        event, consumed = parse_sequence_at(input: input, i: start)
        consumed && [event&.with(alt: true), 1 + consumed]
      end

      # i points to ESC; input[i+1] == '[' (Control Sequence Introducer).
      def parse_csi_at(input:, i:)
        # SGR mouse: ESC [ < Cb ; Cx ; Cy (M|m)
        mouse = parse_sgr_mouse_at(input: input, i: i) if input.getbyte(i + 2) == SGR_MOUSE_MARKER
        return mouse if mouse

        # Linux console F1-F5: the second '[' is not a final byte here.
        return [nil, 4] if input.getbyte(i + 2) == LINUX_FKEY_MARKER && LINUX_FKEYS.cover?(input.getbyte(i + 3))

        j = skip_bytes(input: input, from: i + 2, range: CSI_PARAMS)
        if input.getbyte(j)&.between?(CSI_FINAL_START, CSI_FINAL_END)
          params = input.byteslice(i + 2, j - i - 2)
          return [decode_csi(params: params, final: input.getbyte(j).chr), j - i + 1]
        end

        # Cut short (torn read, or another ESC): drop what there is of it.
        j > i + 2 ? [nil, j - i] : nil
      end

      # Index of the first byte at or after `from` that is outside `range`.
      def skip_bytes(input:, from:, range:)
        from += 1 while from < input.bytesize && range.cover?(input.getbyte(from))
        from
      end

      # i points to ESC; input[i+1] == '['; input[i+2] == '<'. Scan to the
      # final byte (M or m) and decode an SGR mouse event. nil if malformed.
      def parse_sgr_mouse_at(input:, i:)
        j = skip_bytes(input: input, from: i + 3, range: SGR_PARAMS)
        return unless [SGR_MOUSE_PRESS, SGR_MOUSE_RELEASE].include?(input.getbyte(j))

        # Well-formed SGR sequence — consume it whether or not we emit.
        # decode_sgr_mouse returns nil for events we intentionally drop.
        params = input.byteslice(i + 3, j - i - 3)
        [decode_sgr_mouse(params: params, final: input.getbyte(j).chr), j - i + 1]
      end

      def decode_sgr_mouse(params:, final:)
        parts = params.split(";")
        return nil if parts.size != 3

        cb = parts[0].to_i
        return nil if cb.anybits?(SGR_EXTRA_BUTTONS)

        cx = parts[1].to_i
        cy = parts[2].to_i

        shift = cb.anybits?(4)
        alt   = cb.anybits?(8)
        ctrl  = cb.anybits?(16)
        motion = cb.anybits?(32)
        wheel  = cb.anybits?(64)
        btn_bits = cb & 0b11

        button, action = button_and_action(btn_bits: btn_bits, final: final, wheel: wheel, motion: motion)
        return nil if action == :invalid

        # SGR coords are 1-based; convert to 0-based.
        ax = cx - 1
        ay = cy - 1
        MouseEvent.new(button: button, action: action, abs_x: ax, abs_y: ay,
                       shift: shift, alt: alt, ctrl: ctrl)
      end

      def button_from_bits(btn_bits)
        case btn_bits
        when 0 then :left
        when 1 then :middle
        when 2 then :right
        end
      end

      def button_and_action(btn_bits:, final:, wheel:, motion:)
        if wheel
          [WHEEL_BUTTONS[btn_bits], :scroll]
        elsif final == "m"
          # Release. SGR encodes the released button in the low bits;
          # value 3 historically means "unknown" — leave button nil.
          [button_from_bits(btn_bits), :release]
        elsif motion
          # Under any-event tracking (1003) motion arrives with or without a
          # button held: with one it's a drag, without one it's a plain move
          # (hover). Hover is what Button and Tooltip react to.
          button = button_from_bits(btn_bits)
          button ? [button, :drag] : [nil, :move]
        else
          button = button_from_bits(btn_bits)
          return [nil, :invalid] unless button # btn_bits == 3 with no motion bit is unspecified

          [button, :press]
        end
      end

      # i points to ESC; input[i+1] == 'O' (Single Shift 3). Some terminals put
      # modifier digits before the final byte (\eO2P); those are not decoded.
      def parse_ss3_at(input:, i:)
        j = skip_bytes(input: input, from: i + 2, range: SGR_PARAMS)
        return unless input.getbyte(j)&.between?(CSI_FINAL_START, CSI_FINAL_END)

        key = Keys::SS3[input.getbyte(j).chr] if j == i + 2
        [key && KeyEvent.new(key: key), j - i + 1]
      end

      # i points to ESC; input[i+1] == ']' (Operating System Command): a reply
      # such as the background color, ended by BEL or ST (ESC \). Never a key.
      # nil without a body and terminator, so Alt-] followed by typing still works.
      def parse_osc_at(input:, i:)
        j = skip_bytes(input: input, from: i + 2, range: OSC_BODY)
        return if j == i + 2
        return [nil, j - i + 1] if input.getbyte(j) == BEL

        [nil, j - i + 2] if input.byteslice(j, 2) == "\e\\"
      end

      # nil for a sequence we don't decode.
      def decode_csi(params:, final:)
        case final
        when Seq::CSI_SHIFT_TAB[-1]
          KeyEvent.new(key: :tab, shift: true)
        when "~"
          parts = params.split(";")
          key   = Keys::TILDE[parts[0].to_i]
          return unless key

          mod = parts[1]&.to_i
          mod ? KeyEvent.new(key: key, **modifier_flags(mod)) : KeyEvent.new(key: key)
        else
          key = Keys::CSI[final]
          key ||= Keys::CSI_MODIFIED[final] if params.match?(KEY_MODIFIER_PARAMS)
          return unless key

          if params.include?(";")
            mod = params.split(";")[1]&.to_i
            mod ? KeyEvent.new(key: key, **modifier_flags(mod)) : KeyEvent.new(key: key)
          else
            KeyEvent.new(key: key)
          end
        end
      end

      # xterm modifier encoding: param = bitflags + 1
      # bit 0 = shift, bit 1 = alt, bit 2 = ctrl
      def modifier_flags(mod)
        flags = mod - 1
        {
          shift: flags.anybits?(1),
          alt: flags.anybits?(2),
          ctrl: flags.anybits?(4)
        }
      end
    end
  end
end
