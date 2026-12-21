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
    assert_equal chord("+", alt: true), Chord.parse("alt++")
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

  def test_rejects_unemittable_combinations
    %w[ctrl+shift+s ctrl+shift+a ctrl+enter ctrl+tab ctrl+escape ctrl+backspace shift+enter shift+backspace
       shift+escape alt+escape ctrl+shift+tab ctrl+/ ctrl+1 ctrl+@ ctrl+. ctrl+alt+enter
       alt+shift+enter].each do |spec|
      error = assert_raises(Thaum::KeyMappingError, "expected #{spec} to be rejected") { Chord.parse(spec) }
      assert_includes error.message, spec.inspect
    end
  end

  def test_accepts_emittable_combinations_near_the_boundary
    ["ctrl+up", "shift+f1", "ctrl+alt+delete", "ctrl+shift+page_up", "alt+enter", "alt+tab",
     "alt+backspace", "shift+tab", "alt+shift+tab", "ctrl+_", "ctrl+\\", "ctrl+]", "ctrl+^", "alt+ctrl+s", "ctrl+a",
     "enter", "escape"].each do |spec|
      assert_instance_of Chord, Chord.parse(spec), spec
    end
    assert Chord.parse("ctrl+ ").ctrl
    assert_equal " ", Chord.parse("ctrl+ ").key
  end

  def test_rejection_messages_explain_why
    assert_match(/intercept/, error_for("ctrl+c"))
    assert_match(/"A"/, error_for("shift+a"))
  end

  def test_a_one_character_symbol_says_to_use_a_string
    message = error_for(:q)

    assert_includes message, ":q"
    assert_includes message, 'a single character must be a String: use "q" =>'
    assert_includes error_for(:Q), 'use "Q" =>'
  end

  def test_space_says_to_use_a_literal_space
    assert_includes error_for(:space), 'use " "'
    assert_includes error_for("ctrl+space"), 'use "ctrl+ "'
    assert_includes error_for("alt+space"), 'use "alt+ "'
    refute_includes error_for("shift+space"), "use"
  end

  def test_a_capitalized_modifier_says_modifiers_are_lowercase
    %w[Ctrl+s CTRL+s Alt+x ctrl+Shift+up].each do |spec|
      message = error_for(spec)

      assert_includes message, spec.inspect
      assert_includes message, "modifiers are lowercase (ctrl, alt, shift)", spec
    end
  end

  def test_an_unknown_modifier_keeps_the_general_message
    refute_includes error_for("cmd+k"), "lowercase"
    refute_includes error_for(:nope), "single character"
  end

  def test_from_event_round_trips
    assert_equal Chord.parse("ctrl+s"), Chord.from_event(Thaum::KeyEvent.new(key: "s", ctrl: true))
    assert_equal Chord.parse("A"), Chord.from_event(Thaum::KeyEvent.new(key: "A"))
    assert_equal Chord.parse("shift+tab"), Chord.from_event(Thaum::KeyEvent.new(key: :tab, shift: true))
    refute_equal Chord.parse("a"), Chord.from_event(Thaum::KeyEvent.new(key: "A"))
  end

  def test_to_s
    assert_equal "ctrl+s", Chord.parse("ctrl+s").to_s
    assert_equal "ctrl+alt+shift+up", Chord.parse("shift+alt+ctrl+up").to_s
    assert_equal "up", Chord.parse(:up).to_s
    assert_equal "alt++", Chord.parse("alt++").to_s
  end

  private

  def error_for(spec)
    assert_raises(Thaum::KeyMappingError) { Chord.parse(spec) }.message
  end
end
