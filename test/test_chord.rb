# frozen_string_literal: true

require "test_helper"

class TestChord < Minitest::Test
  Chord = Thaum::Chord

  def chord(key, ctrl: false, alt: false, shift: false)
    Chord.new(key: key, ctrl: ctrl, alt: alt, shift: shift)
  end

  def test_symbol_is_named_key
    assert_equal chord(:up), Chord.parse(:up)
  end

  def test_single_char_string_is_literal
    assert_equal "/", Chord.parse("/").key
    assert_equal " ", Chord.parse(" ").key
    assert_equal "+", Chord.parse("+").key
  end

  def test_chord_string
    assert_equal chord("_", ctrl: true, alt: true), Chord.parse("ctrl+alt+_")
    assert_equal chord("+", ctrl: true), Chord.parse("ctrl++")
    assert_equal chord(:tab, shift: true), Chord.parse("shift+tab")
    assert_equal chord(:enter, alt: true), Chord.parse("alt+enter")
  end

  def test_ctrl_letter_case_folds_alt_does_not
    assert_equal Chord.parse("ctrl+s"), Chord.parse("ctrl+S")
    refute_equal Chord.parse("alt+s"), Chord.parse("alt+S")
  end

  def test_rejects
    [:backtab, :nope, "cmd+k", "ctrl+c", "ctrl+z", "shift+a", "ctrl+i", "ctrl+m",
     "ctrl+h", "ctrl+j", "ctrl+[", "ctrl+nope", "", 42].each do |spec|
      error = assert_raises(Thaum::KeyMappingError, "expected #{spec.inspect} to be rejected") { Chord.parse(spec) }
      assert_includes error.message, spec.inspect
    end
  end

  def test_rejection_messages_explain_why
    assert_match(/intercept/, error_for("ctrl+c"))
    assert_match(/"A"/, error_for("shift+a"))
  end

  def test_from_event_round_trips
    assert_equal Chord.parse("ctrl+s"), Chord.from_event(Thaum::KeyEvent.new(key: "s", ctrl: true))
    assert_equal Chord.parse("A"), Chord.from_event(Thaum::KeyEvent.new(key: "A"))
    assert_equal Chord.parse("shift+tab"), Chord.from_event(Thaum::KeyEvent.new(key: :tab, shift: true))
    refute_equal Chord.parse("a"), Chord.from_event(Thaum::KeyEvent.new(key: "A"))
  end

  def test_to_s
    assert_equal "ctrl+s", Chord.parse("ctrl+s").to_s
    assert_equal "ctrl+alt+shift+tab", Chord.parse("shift+alt+ctrl+tab").to_s
    assert_equal "up", Chord.parse(:up).to_s
    assert_equal "ctrl++", Chord.parse("ctrl++").to_s
  end

  private

  def error_for(spec)
    assert_raises(Thaum::KeyMappingError) { Chord.parse(spec) }.message
  end
end
