# frozen_string_literal: true

require "test_helper"
require "minitest/mock"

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
    [:backtab, :nope, "cmd+k", "ctrl+c", "shift+a", "ctrl+i", "ctrl+m",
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
     "alt+backspace", "shift+tab", "alt+shift+tab", "ctrl+_", "ctrl+\\", "ctrl+]", "ctrl+^", "alt+ctrl+s",
     "ctrl+a"].each do |spec|
      assert_instance_of Chord, Chord.parse(spec), spec
    end
    assert Chord.parse("ctrl+ ").ctrl
    assert_equal " ", Chord.parse("ctrl+ ").key
  end

  def test_rejection_messages_explain_why
    assert_match(/intercept/, error_for("ctrl+c"))
    assert_includes error_for("ctrl++"), 'ctrl with "+"'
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

  def test_a_chord_written_as_a_symbol_says_to_use_a_string
    message = error_for(:"ctrl+s")

    assert_includes message, 'a chord must be a String: use "ctrl+s" => …'
    refute_includes message, "lowercase"
    assert_includes error_for(:"alt+shift+up"), 'use "alt+shift+up" =>'
  end

  def test_a_capitalized_modifier_in_a_symbol_still_says_lowercase
    assert_includes error_for(:"Ctrl+s"), "modifiers are lowercase"
  end

  def test_a_control_character_names_the_spelling_that_arrives
    {
      "\t" => "tab: …", "\r" => "enter: …", "\n" => "enter: …", "\b" => "backspace: …", "\x7f" => "backspace: …",
      "\e" => "escape: …", "\x00" => '"ctrl+ "', "\x01" => '"ctrl+a"', "\x19" => '"ctrl+y"',
      "\x1c" => '"ctrl+\\\\"', "\x1f" => '"ctrl+_"'
    }.each do |spec, spelling|
      message = error_for(spec)

      assert_includes message, "a control character", spec.inspect
      assert_includes message, "use #{spelling}", spec.inspect
    end
  end

  def test_a_modified_control_character_names_the_modified_spelling
    {
      "alt+\t" => '"alt+tab"', "alt+\r" => '"alt+enter"', "alt+\x7f" => '"alt+backspace"',
      "alt+\x01" => '"ctrl+alt+a"', "shift+\t" => '"shift+tab"'
    }.each do |spec, spelling|
      message = error_for(spec)

      assert_includes message, "a control character", spec.inspect
      assert_includes message, "use #{spelling}", spec.inspect
    end
  end

  def test_a_modified_control_character_that_cannot_arrive_says_so
    # ^Z is suspend, intercepted before any mapping sees it.
    Signal.stub(:list, Signal.list.merge("TSTP" => 18)) do
      %W[alt+\e ctrl+\t \x1a].each do |spec|
        message = error_for(spec)

        assert_includes message, "a control character", spec.inspect
        assert_includes message, "can never arrive", spec.inspect
        refute_includes message, "use ", spec.inspect
      end
    end
  end

  # Without job control (no SIGTSTP, e.g. Windows) Ctrl-Z is an ordinary key.
  def test_ctrl_z_is_mappable_without_job_control
    Signal.stub(:list, Signal.list.except("TSTP")) do
      assert_equal "ctrl+z", Chord.parse("ctrl+z").to_s
      assert_includes error_for("\x1a"), 'use "ctrl+z" => …'
    end
  end

  def test_ctrl_z_is_rejected_with_job_control
    Signal.stub(:list, Signal.list.merge("TSTP" => 18)) do
      assert_includes error_for("ctrl+z"), "suspend"
    end
  end

  def test_an_empty_spec_names_no_key
    ["", :"", nil, []].each do |spec|
      assert_includes error_for(spec), "#{spec.inspect} names no key", spec.inspect
    end
  end

  def test_a_trailing_plus_names_a_modifier_but_no_key
    ["ctrl+", "alt+", "ctrl+alt+", "shift+"].each do |spec|
      message = error_for(spec)

      assert_includes message, spec.inspect
      assert_includes message, "names a modifier but no key", spec
      assert_includes message, '"ctrl+s"', spec
      refute_includes message, "must be a String", spec
    end
    assert_equal chord("+", alt: true), Chord.parse("alt++")
    refute_includes error_for("ctrl++"), "names a modifier but no key"
  end

  def test_a_modified_newline_names_the_spelling_that_arrives
    message = error_for("alt+\n")

    assert_includes message, "a control character"
    assert_includes message, 'use "alt+enter"'
  end

  def test_a_named_key_written_as_a_string_says_to_use_the_symbol
    { "up" => "use up: …", "enter" => "use enter: …", "escape" => "use escape: …",
      "page_down" => "use page_down: …" }.each do |spec, hint|
      message = error_for(spec)

      assert_includes message, spec.inspect
      assert_includes message, "a named key is a Symbol", spec
      assert_includes message, hint, spec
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
