# frozen_string_literal: true

require "test_helper"

class TestInputParser < Minitest::Test
  def parse(bytes)
    Thaum::Input::Parser.parse(bytes)
  end

  def key(k:, ctrl: false, alt: false, shift: false)
    Thaum::KeyEvent.new(key: k, ctrl: ctrl, alt: alt, shift: shift)
  end

  # --- Printable characters ---

  def test_printable_char
    assert_equal [key(k: "a")], parse("a")
  end

  def test_printable_uppercase
    assert_equal [key(k: "A")], parse("A")
  end

  def test_multiple_printable_chars
    assert_equal [key(k: "h"), key(k: "i")], parse("hi")
  end

  # --- Special ground-state keys ---

  def test_enter_cr
    assert_equal [key(k: :enter)], parse("\r")
  end

  def test_enter_lf
    assert_equal [key(k: :enter)], parse("\n")
  end

  def test_tab
    assert_equal [key(k: :tab)], parse("\t")
  end

  def test_backspace_del
    assert_equal [key(k: :backspace)], parse("\x7f")
  end

  def test_backspace_bs
    assert_equal [key(k: :backspace)], parse("\x08")
  end

  # --- Ctrl + letter ---

  def test_ctrl_a
    assert_equal [key(k: "a", ctrl: true)], parse("\x01")
  end

  def test_ctrl_c
    assert_equal [key(k: "c", ctrl: true)], parse("\x03")
  end

  def test_ctrl_z
    assert_equal [key(k: "z", ctrl: true)], parse("\x1a")
  end

  # --- Remaining C0 controls (ctrl-space, ctrl-\\ ] ^ _) ---

  def test_nul_is_ctrl_space
    assert_equal [key(k: " ", ctrl: true)], parse("\x00")
  end

  def test_fs_gs_rs_us_are_ctrl_punctuation
    assert_equal [key(k: "\\", ctrl: true), key(k: "]", ctrl: true),
                  key(k: "^", ctrl: true), key(k: "_", ctrl: true)],
                 parse("\x1c\x1d\x1e\x1f")
  end

  # --- UTF-8 ---

  def test_two_byte_utf8_char
    assert_equal %w[h é l l o].map { |c| key(k: c) }, parse("héllo".b)
  end

  def test_decoded_char_is_utf8_encoded
    event = parse("é".b).first
    assert_equal Encoding::UTF_8, event.key.encoding
    assert_equal "é", event.key
  end

  def test_three_byte_utf8_char
    assert_equal [key(k: "日"), key(k: "€")], parse("日€".b)
  end

  def test_four_byte_utf8_char
    assert_equal [key(k: "🙂")], parse("🙂".b)
  end

  def test_alt_utf8_char
    assert_equal [key(k: "é", alt: true), key(k: "x")], parse("\eéx".b)
  end

  def test_alt_ctrl_key_keeps_ctrl
    assert_equal [key(k: " ", ctrl: true, alt: true), key(k: "c", ctrl: true, alt: true)],
                 parse("\e\x00\e\x03")
  end

  def test_invalid_lead_byte_is_dropped
    assert_equal [key(k: "a"), key(k: "b")], parse("a\xFFb".b)
  end

  def test_stray_continuation_byte_is_dropped
    assert_equal [key(k: "a"), key(k: "b")], parse("a\x80b".b)
  end

  def test_lead_byte_with_missing_continuation_drops_only_the_lead
    assert_equal [key(k: "a"), key(k: "b")], parse("a\xC3b".b)
  end

  def test_overlong_encoding_is_dropped
    # 0xC0 0xAF is an overlong "/" — invalid UTF-8; neither byte is a key.
    assert_equal [key(k: "a")], parse("a\xC0\xAF".b)
  end

  def test_truncated_trailing_sequence_does_not_raise
    assert_equal [key(k: "a")], parse("a\xE6\x97".b)
  end

  # --- Escape alone ---

  def test_escape_key
    assert_equal [key(k: :escape)], parse("\e")
  end

  # --- Arrow keys (CSI) ---

  def test_arrow_up
    assert_equal [key(k: :up)], parse("\e[A")
  end

  def test_arrow_down
    assert_equal [key(k: :down)], parse("\e[B")
  end

  def test_arrow_right
    assert_equal [key(k: :right)], parse("\e[C")
  end

  def test_arrow_left
    assert_equal [key(k: :left)], parse("\e[D")
  end

  # --- Navigation keys (CSI letter) ---

  def test_home_csi_h
    assert_equal [key(k: :home)], parse("\e[H")
  end

  def test_end_csi_f
    assert_equal [key(k: :end)], parse("\e[F")
  end

  def test_shift_tab
    assert_equal [key(k: :tab, shift: true)], parse("\e[Z")
  end

  # --- Tilde sequences ---

  def test_insert
    assert_equal [key(k: :insert)], parse("\e[2~")
  end

  def test_delete
    assert_equal [key(k: :delete)], parse("\e[3~")
  end

  def test_page_up
    assert_equal [key(k: :page_up)], parse("\e[5~")
  end

  def test_page_down
    assert_equal [key(k: :page_down)], parse("\e[6~")
  end

  # --- Function keys via SS3 ---

  def test_f1_ss3
    assert_equal [key(k: :f1)], parse("\eOP")
  end

  def test_f2_ss3
    assert_equal [key(k: :f2)], parse("\eOQ")
  end

  def test_f3_ss3
    assert_equal [key(k: :f3)], parse("\eOR")
  end

  def test_f4_ss3
    assert_equal [key(k: :f4)], parse("\eOS")
  end

  # --- Function keys via CSI tilde ---

  def test_f5
    assert_equal [key(k: :f5)], parse("\e[15~")
  end

  def test_f6
    assert_equal [key(k: :f6)], parse("\e[17~")
  end

  def test_f11
    assert_equal [key(k: :f11)], parse("\e[23~")
  end

  def test_f12
    assert_equal [key(k: :f12)], parse("\e[24~")
  end

  # --- Alt + char ---

  def test_alt_char
    assert_equal [key(k: "a", alt: true)], parse("\ea")
  end

  def test_alt_uppercase
    assert_equal [key(k: "A", alt: true)], parse("\eA")
  end

  # --- Unrecognized sequences ---
  # :escape quits apps and dismisses overlays, so it may only come from a lone
  # ESC. A complete sequence we don't decode is consumed whole; the trailing
  # "x" proves nothing of it was left behind (or over-consumed).

  {
    "CSI-u" => "\e[97;5u", "rxvt shift-up" => "\e[a", "f13" => "\e[25~", "keypad 5" => "\e[E",
    "modifyOtherKeys" => "\e[27;5;13~", "focus-in" => "\e[I", "focus-out" => "\e[O",
    "cursor position" => "\e[12;40R", "device attributes" => "\e[?1;2c", "mode report" => "\e[?2026;2$y",
    "linux console f1" => "\e[[A", "unmodified CSI P" => "\e[P", "malformed mouse" => "\e[<x",
    "rxvt ctrl-up" => "\eOa", "keypad 5 (SS3)" => "\eOu", "modified SS3" => "\eO1;2P",
    "OSC ended by BEL" => "\e]11;rgb:0000/0000/0000\a", "OSC ended by ST" => "\e]11;rgb:0000/0000/0000\e\\",
    "OSC with UTF-8" => "\e]2;caf\u00e9\a"
  }.each do |name, bytes|
    define_method("test_unrecognized_#{name.gsub(/\W+/, '_')}_is_consumed") do
      assert_equal [key(k: "x")], parse("#{bytes}x".b)
    end
  end

  def test_truncated_csi_is_dropped_not_escape
    assert_equal [], parse("\e[1;5")
  end

  def test_csi_interrupted_by_another_sequence_keeps_the_second
    assert_equal [key(k: :up)], parse("\e[1;5\e[A")
  end

  # --- Alt + a key that also introduces a sequence ---

  def test_alt_introducer_keys_alone
    assert_equal [key(k: "[", alt: true)], parse("\e[")
    assert_equal [key(k: "O", alt: true)], parse("\eO")
    assert_equal [key(k: "]", alt: true)], parse("\e]")
  end

  def test_alt_introducer_keys_followed_by_a_sequence
    assert_equal [key(k: "[", alt: true), key(k: :up)], parse("\e[\e[A")
    assert_equal [key(k: "O", alt: true), key(k: :up)], parse("\eO\e[A")
  end

  def test_alt_bracket_followed_by_unterminated_text_stays_typed
    assert_equal [key(k: "]", alt: true), key(k: "1"), key(k: :enter)], parse("\e]1\r")
  end

  def test_alt_bracket_then_alt_backslash_is_not_an_empty_osc
    assert_equal [key(k: "]", alt: true), key(k: "\\", alt: true)], parse("\e]\e\\")
  end

  # --- ESC-prefixed sequences (Alt + special key) ---

  def test_esc_prefixed_sequence_is_alt
    assert_equal [key(k: :up, alt: true)], parse("\e\e[A")
    assert_equal [key(k: :f1, alt: true)], parse("\e\eOP")
    assert_equal [key(k: :up, alt: true, ctrl: true)], parse("\e\e[1;5A")
  end

  def test_esc_prefixed_unrecognized_sequence_is_consumed
    assert_equal [key(k: "x")], parse("\e\e[25~x")
  end

  def test_double_escape_is_two_escapes
    assert_equal [key(k: :escape), key(k: :escape)], parse("\e\e")
  end

  def test_escape_then_esc_prefixed_sequence_keeps_the_escape
    assert_equal [key(k: :escape), key(k: :up, alt: true)], parse("\e\e\e[A")
  end

  def test_escape_then_mouse_report_stays_escape
    # Mouse motion is always reported, so Escape pressed while the pointer
    # moves arrives glued to a report.
    events = parse("\e\e[<35;7;8M")
    assert_equal key(k: :escape), events.first
    assert_equal [:move], events.drop(1).map(&:action)
  end

  def test_escape_then_paste_stays_escape
    assert_equal [key(k: :escape), paste("hi")], parse("\e\e[200~hi\e[201~")
    assert_equal [key(k: :escape)], parse("\e\e[201~")
  end

  def test_escape_then_osc_reply_stays_escape
    assert_equal [key(k: :escape)], parse("\e\e]11;rgb:0/0/0\a")
  end

  # --- Keypad Enter and modified F1-F4 ---

  def test_keypad_enter
    assert_equal [key(k: :enter)], parse("\eOM")
  end

  def test_modified_f1_to_f4
    assert_equal [key(k: :f1, shift: true)], parse("\e[1;2P")
    assert_equal [key(k: :f2, alt: true)], parse("\e[1;3Q")
    assert_equal [key(k: :f3, ctrl: true)], parse("\e[1;5R")
    assert_equal [key(k: :f4, shift: true, ctrl: true)], parse("\e[1;6S")
  end

  def test_cursor_position_on_row_one_is_not_f3
    # Same final byte as modified F3; only 2..16 are modifier values.
    assert_equal [], parse("\e[1;1R")
    assert_equal [], parse("\e[1;40R")
  end

  # --- Modified arrow keys ---

  def test_shift_up
    assert_equal [key(k: :up, shift: true)], parse("\e[1;2A")
  end

  def test_ctrl_up
    assert_equal [key(k: :up, ctrl: true)], parse("\e[1;5A")
  end

  # --- Multiple events in one string ---

  def test_sequence_of_chars_and_enter
    assert_equal [key(k: "h"), key(k: "i"), key(k: :enter)], parse("hi\r")
  end

  def test_arrow_followed_by_char
    assert_equal [key(k: :up), key(k: "x")], parse("\e[Ax")
  end

  def test_two_escape_sequences
    assert_equal [key(k: :up), key(k: :down)], parse("\e[A\e[B")
  end

  # --- Bracketed paste ---

  def paste(text) = Thaum::PasteEvent.new(text: text)

  def test_bracketed_paste_emits_single_paste_event
    assert_equal [paste("hello world")], parse("\e[200~hello world\e[201~")
  end

  def test_bracketed_paste_preserves_newlines_and_tabs
    body = "first line\nsecond\ttab\rCR"
    assert_equal [paste(body)], parse("\e[200~#{body}\e[201~")
  end

  def test_bracketed_paste_does_not_interpret_control_chars
    # 0x03 (^C) and 0x7f (backspace) inside a paste must NOT become KeyEvents.
    body = "x\x03y\x7fz"
    assert_equal [paste(body)], parse("\e[200~#{body}\e[201~")
  end

  def test_keys_around_a_paste_are_preserved
    events = parse("a\e[200~hi\e[201~b")
    assert_equal [key(k: "a"), paste("hi"), key(k: "b")], events
  end

  def test_two_consecutive_pastes
    events = parse("\e[200~one\e[201~\e[200~two\e[201~")
    assert_equal [paste("one"), paste("two")], events
  end

  def test_paste_spanning_two_parse_calls
    parser = Thaum::Input::Parser.new
    first  = parser.parse("\e[200~hel")
    second = parser.parse("lo\e[201~done")
    assert_equal [], first, "no events while paste body is incomplete"
    assert_equal [paste("hello"), key(k: "d"), key(k: "o"), key(k: "n"), key(k: "e")], second
  end

  def test_paste_with_embedded_escape_byte_inside_body
    # A raw ESC inside the paste body must be preserved verbatim — not
    # treated as the start of an escape sequence.
    body = "before\eafter"
    assert_equal [paste(body)], parse("\e[200~#{body}\e[201~")
  end

  def test_empty_paste
    assert_equal [paste("")], parse("\e[200~\e[201~")
  end

  # --- Paste encoding ---
  # readpartial returns BINARY (ASCII-8BIT) bytes. A PasteEvent must carry
  # UTF-8 text, or inserting it into a UTF-8 string with non-ASCII raises
  # Encoding::CompatibilityError. Equality alone can't catch this for ASCII
  # bodies ("a" == "a".b), so assert on the encoding directly.

  def test_paste_text_is_utf8
    event = parse("\e[200~caf\xC3\xA9\e[201~".b).first
    assert_equal Encoding::UTF_8, event.text.encoding
    assert_equal "café", event.text
    assert_equal "naïve café", +"naïve " << event.text
  end

  def test_paste_multibyte_char_split_across_reads_is_reassembled
    parser = Thaum::Input::Parser.new
    assert_equal [], parser.parse("\e[200~caf\xC3".b)
    event = parser.parse("\xA9\e[201~".b).first
    assert_equal "café", event.text
    assert_predicate event.text, :valid_encoding?
  end

  def test_paste_with_invalid_utf8_is_scrubbed
    event = parse("\e[200~a\xFFb\e[201~".b).first
    assert_equal Encoding::UTF_8, event.text.encoding
    assert_predicate event.text, :valid_encoding?
    assert_equal "a\uFFFDb", event.text
  end

  # --- Paste markers split across parse() calls ---
  # The Reader only hides a split marker when the rest arrives within
  # ESCAPE_TIMEOUT; on a slow link the parser sees the halves in separate calls.

  def test_paste_end_marker_split_at_every_offset
    (1...Thaum::Input::Parser::PASTE_END.bytesize).each do |cut|
      head = Thaum::Input::Parser::PASTE_END.byteslice(0, cut)
      tail = Thaum::Input::Parser::PASTE_END.byteslice(cut..)
      parser = Thaum::Input::Parser.new
      first = parser.parse("\e[200~abc#{head}")
      second = parser.parse("#{tail}xy")
      assert_equal [], first, "cut=#{cut}: nothing emitted before the marker completes"
      assert_equal [paste("abc"), key(k: "x"), key(k: "y")], second, "cut=#{cut}"
    end
  end

  def test_paste_end_marker_split_one_byte_per_call
    parser = Thaum::Input::Parser.new
    events = ["\e[200~ab", *Thaum::Input::Parser::PASTE_END.chars, "\r"].flat_map { |c| parser.parse(c) }
    assert_equal [paste("ab"), key(k: :enter)], events
  end

  def test_partial_end_marker_that_does_not_complete_stays_in_the_paste
    parser = Thaum::Input::Parser.new
    assert_equal [], parser.parse("\e[200~a\e[20")
    assert_equal [paste("a\e[20x")], parser.parse("x\e[201~")
  end

  # --- Stray paste-end ---

  def test_stray_paste_end_is_dropped_not_escape
    assert_equal [key(k: "a"), key(k: "b")], parse("a\e[201~b")
  end

  # --- Oversized paste ---
  # Past MAX_PASTE_BYTES the buffer is flushed as a PasteEvent to bound
  # memory, but the parser stays in paste mode: the rest of the paste must
  # not be decoded as live keys (an Enter or a closing \e[201~ in pasted text
  # would otherwise submit a form or dismiss an overlay).

  def test_oversized_paste_is_flushed_and_stays_in_paste_mode
    max = Thaum::Input::Parser::MAX_PASTE_BYTES
    parser = Thaum::Input::Parser.new
    events = parser.parse("\e[200~#{'x' * (max + 10)}".b)
    assert_equal 1, events.size, "paste flushed once it exceeds the cap"
    assert_instance_of Thaum::PasteEvent, events.first
    assert_operator events.first.text.bytesize, :>=, max
    assert_equal [paste("line2\rline3")], parser.parse("line2\rline3\e[201~")
    assert_equal [key(k: "a")], parser.parse("a"), "keys decode again after \\e[201~"
  end

  def test_oversized_paste_flushed_across_reads
    max = Thaum::Input::Parser::MAX_PASTE_BYTES
    parser = Thaum::Input::Parser.new
    assert_equal [], parser.parse("\e[200~#{'x' * (max - 1)}".b)
    events = parser.parse("yyyy".b)
    assert_equal 1, events.size
    assert_equal "#{'x' * (max - 1)}yyyy", events.first.text
    assert_equal [paste("b")], parser.parse("b\e[201~")
  end

  def test_oversized_flush_keeps_a_split_end_marker
    max = Thaum::Input::Parser::MAX_PASTE_BYTES
    parser = Thaum::Input::Parser.new
    events = parser.parse("\e[200~#{'x' * max}\e[20".b)
    assert_equal [paste("x" * max)], events
    assert_equal [key(k: "z")], parser.parse("1~z")
  end

  def test_oversized_flush_keeps_a_split_utf8_character
    max = Thaum::Input::Parser::MAX_PASTE_BYTES
    parser = Thaum::Input::Parser.new
    events = parser.parse("\e[200~#{'x' * max}\xC3".b)
    assert_equal [paste("x" * max)], events
    assert_equal [paste("\u00e9")], parser.parse("\xA9\e[201~".b)
  end

  # --- Ending a paste early (Reader's idle timeout) ---

  def test_end_paste_flushes_and_leaves_paste_mode
    parser = Thaum::Input::Parser.new
    assert_equal [], parser.parse("\e[200~abc")
    assert parser.paste_pending?
    assert_equal [paste("abc")], parser.end_paste
    refute parser.paste_pending?
    assert_equal [key(k: "c", ctrl: true)], parser.parse("\x03")
  end

  def test_end_paste_emits_held_partial_marker_as_text
    parser = Thaum::Input::Parser.new
    parser.parse("\e[200~a\e[20")
    assert_equal [paste("a\e[20")], parser.end_paste
  end

  def test_end_paste_after_oversized_flush_with_nothing_buffered_emits_nothing
    parser = Thaum::Input::Parser.new
    parser.parse("\e[200~#{'x' * Thaum::Input::Parser::MAX_PASTE_BYTES}".b)
    assert_equal [], parser.end_paste
    refute parser.paste_pending?
  end

  def test_end_paste_outside_a_paste_is_a_noop
    parser = Thaum::Input::Parser.new
    refute parser.paste_pending?
    assert_equal [], parser.end_paste
  end

  def test_late_paste_end_after_end_paste_is_dropped
    parser = Thaum::Input::Parser.new
    parser.parse("\e[200~abc")
    parser.end_paste
    assert_equal [key(k: "d")], parser.parse("d\e[201~")
  end
end
