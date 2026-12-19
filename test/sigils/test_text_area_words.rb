# frozen_string_literal: true

require "test_helper"

# Select-all, word motion (Ctrl/Alt-arrow, with Shift to select) and
# double-click to select a word.
class TestTextAreaWords < Minitest::Test
  def key(name, **) = Thaum::KeyEvent.new(key: name, **)
  def ctrl(name, **) = key(name, ctrl: true, **)
  def alt(name, **) = key(name, alt: true, **)

  def area(value: "", **) = Thaum::TextArea.new(value: value, **)

  def press(area, *keys)
    keys.each { |k| area.on_key(k.is_a?(Thaum::KeyEvent) ? k : key(k)) }
    area
  end

  def recording_emits(area)
    emitted = []
    area.define_singleton_method(:emit) { |e| emitted << e }
    emitted
  end

  def click(area, x:, y: 0, shift: false)
    area.on_mouse(Thaum::MouseEvent.new(button: :left, action: :press, x: x, y: y, abs_x: x, abs_y: y, shift: shift))
    area.on_mouse(Thaum::MouseEvent.new(button: :left, action: :release, x: x, y: y, abs_x: x, abs_y: y, shift: shift))
  end

  def drag(area, x:, y: 0)
    area.on_mouse(Thaum::MouseEvent.new(button: :left, action: :drag, x: x, y: y, abs_x: x, abs_y: y))
  end

  # A TextArea whose clock reads @now, so tests set the time between clicks.
  def clocked(value)
    @now = 0.0
    area(value: value, clock: -> { @now })
  end

  def start(area) = press(area, ctrl(:home))

  # --- Select all ---

  def test_ctrl_a_selects_everything_with_the_cursor_at_the_end
    a = press(area(value: "ab\ncd"), key(:home, ctrl: true), ctrl("a"))
    assert_equal ([0, 0]...[1, 2]), a.selection
    assert_equal "ab\ncd", a.selected_text
    assert_equal [1, 2], a.cursor
  end

  def test_ctrl_a_is_consumed
    a = area(value: "ab")
    emitted = recording_emits(a)
    press(a, ctrl("a"))
    assert_empty emitted
  end

  def test_ctrl_a_on_empty_text_selects_nothing_and_is_still_consumed
    a = area
    emitted = recording_emits(a)
    press(a, ctrl("a"))
    assert_nil a.selection
    assert_empty emitted
  end

  def test_typing_after_select_all_replaces_the_text
    a = press(area(value: "ab\ncd"), ctrl("a"), "x")
    assert_equal "x", a.value
  end

  def test_select_all_keys_are_configurable
    a = area(value: "ab", select_all_keys: [alt("a")])
    emitted = recording_emits(a)
    press(a, ctrl("a"))
    assert_nil a.selection
    assert_equal [ctrl("a")], emitted
    press(a, alt("a"))
    assert_equal "ab", a.selected_text
  end

  def test_empty_select_all_keys_let_ctrl_a_bubble
    a = area(value: "ab", select_all_keys: [])
    emitted = recording_emits(a)
    press(a, ctrl("a"))
    assert_equal [ctrl("a")], emitted
    assert_nil a.selection
  end

  # --- Word motion ---

  def test_ctrl_right_moves_to_the_end_of_each_word
    a = start(area(value: "foo bar  baz"))
    assert_equal [0, 3], press(a, ctrl(:right)).cursor
    assert_equal [0, 7], press(a, ctrl(:right)).cursor
    assert_equal [0, 12], press(a, ctrl(:right)).cursor
    assert_equal [0, 12], press(a, ctrl(:right)).cursor
  end

  def test_ctrl_left_moves_to_the_start_of_each_word
    a = area(value: "foo bar  baz")
    assert_equal [0, 9], press(a, ctrl(:left)).cursor
    assert_equal [0, 4], press(a, ctrl(:left)).cursor
    assert_equal [0, 0], press(a, ctrl(:left)).cursor
    assert_equal [0, 0], press(a, ctrl(:left)).cursor
  end

  def test_alt_arrows_move_by_word_too
    a = area(value: "foo bar")
    assert_equal [0, 4], press(a, alt(:left)).cursor
    assert_equal [0, 7], press(a, alt(:right)).cursor
  end

  # macOS Option-Left/Right without "Option as Meta" arrive as ESC b / ESC f.
  def test_alt_b_and_alt_f_move_by_word_and_are_consumed
    a = area(value: "foo bar")
    emitted = recording_emits(a)
    assert_equal [0, 4], press(a, alt("b")).cursor
    assert_equal [0, 0], press(a, alt("b")).cursor
    assert_equal [0, 3], press(a, alt("f")).cursor
    assert_equal [0, 7], press(a, alt("f")).cursor
    assert_equal "foo bar", a.value
    assert_empty emitted
  end

  def test_alt_b_drops_the_selection_and_moves_like_ctrl_left
    a = press(area(value: "foo bar"), key(:left, shift: true), key(:left, shift: true), alt("b"))
    assert_nil a.selection
    assert_equal [0, 4], a.cursor
  end

  def test_alt_b_and_alt_f_parse_from_the_terminal_and_move_by_word
    a = area(value: "foo bar")
    Thaum::Input::Parser.new.parse("\eb\eb\ef").each { |e| a.on_key(e) }
    assert_equal [0, 3], a.cursor
  end

  # The parser reports Option-Shift-B as "B" with no shift flag, so it can't
  # be told from a deliberate Alt-Shift-B shortcut: it bubbles, unclaimed.
  def test_uppercase_alt_b_and_alt_f_and_ctrl_alt_variants_still_bubble
    keys = [alt("B"), alt("F"), alt("b", ctrl: true), alt("f", ctrl: true)]
    a = area(value: "foo bar")
    emitted = recording_emits(a)
    press(a, *keys)
    assert_equal keys, emitted
    assert_equal [0, 7], a.cursor
    assert_nil a.selection
  end

  def test_punctuation_separates_words
    a = start(area(value: "foo.bar(baz)"))
    assert_equal [0, 3], press(a, ctrl(:right)).cursor
    assert_equal [0, 7], press(a, ctrl(:right)).cursor
    assert_equal [0, 11], press(a, ctrl(:right)).cursor
  end

  def test_word_motion_crosses_line_breaks
    a = start(area(value: "foo\n  bar"))
    press(a, key(:end))
    assert_equal [1, 5], press(a, ctrl(:right)).cursor
    assert_equal [1, 2], press(a, ctrl(:left)).cursor
    assert_equal [0, 0], press(a, ctrl(:left)).cursor
  end

  def test_word_motion_steps_over_whole_clusters
    a = area(value: "café 👍🏽 ok")
    assert_equal [0, 7], press(a, ctrl(:left)).cursor
    assert_equal [0, 0], press(a, ctrl(:left)).cursor
    assert_equal [0, 4], press(a, ctrl(:right)).cursor
  end

  def test_emoji_that_start_with_a_word_character_are_not_part_of_a_word
    %W[1\uFE0F\u20E3 \u2139\uFE0F 1\u20E3].each do |emoji|
      a = start(area(value: "foo#{emoji}bar"))
      assert_equal [0, 3], press(a, ctrl(:right)).cursor, emoji.inspect
      assert_equal [0, 7], press(a, ctrl(:right)).cursor, emoji.inspect
    end
  end

  def test_digits_and_combining_marks_stay_part_of_a_word
    a = start(area(value: "a1e\u0301b c"))
    assert_equal [0, 4], press(a, ctrl(:right)).cursor
  end

  def test_ctrl_shift_right_selects_a_word
    a = press(start(area(value: "foo bar")), ctrl(:right, shift: true))
    assert_equal "foo", a.selected_text
    press(a, ctrl(:right, shift: true))
    assert_equal "foo bar", a.selected_text
  end

  def test_alt_shift_left_selects_a_word_backwards
    a = press(area(value: "foo bar"), alt(:left, shift: true))
    assert_equal ([0, 4]...[0, 7]), a.selection
    assert_equal [0, 4], a.cursor
  end

  def test_unshifted_word_motion_drops_the_selection_and_moves
    a = press(area(value: "foo bar"), key(:left, shift: true), key(:left, shift: true), ctrl(:left))
    assert_nil a.selection
    assert_equal [0, 4], a.cursor
  end

  # --- Double-click ---

  def test_double_click_selects_the_word_under_the_pointer
    a = clocked("foo bar baz")
    click(a, x: 5)
    @now = 0.2
    click(a, x: 5)
    assert_equal ([0, 4]...[0, 7]), a.selection
    assert_equal [0, 7], a.cursor
  end

  def test_slow_second_click_is_a_plain_click
    a = clocked("foo bar baz")
    click(a, x: 5)
    @now = 1.0
    click(a, x: 5)
    assert_nil a.selection
    assert_equal [0, 5], a.cursor
  end

  def test_second_click_elsewhere_is_a_plain_click
    a = clocked("foo bar baz")
    click(a, x: 5)
    @now = 0.1
    click(a, x: 9)
    assert_nil a.selection
    assert_equal [0, 9], a.cursor
  end

  def test_double_click_on_spaces_selects_the_run_of_spaces
    a = clocked("foo   bar")
    2.times { click(a, x: 4) }
    assert_equal ([0, 3]...[0, 6]), a.selection
  end

  def test_double_click_past_the_end_of_a_line_selects_its_last_word
    a = clocked("foo bar\nx")
    2.times { click(a, x: 9) }
    assert_equal "bar", a.selected_text
  end

  def test_double_click_on_an_empty_line_selects_nothing
    a = clocked("foo\n\nbar")
    2.times { click(a, x: 0, y: 1) }
    assert_nil a.selection
    assert_equal [1, 0], a.cursor
  end

  def test_third_quick_click_starts_over
    a = clocked("foo bar")
    3.times { click(a, x: 5) }
    assert_nil a.selection
    assert_equal [0, 5], a.cursor
  end

  def test_shift_click_is_not_counted_as_a_second_click
    a = clocked("foo bar")
    click(a, x: 1)
    click(a, x: 1, shift: true)
    assert_nil a.selection
    click(a, x: 1)
    assert_equal "foo", a.selected_text
  end

  def test_drag_after_double_click_extends_from_the_word_start
    a = clocked("foo bar baz")
    2.times { click(a, x: 5) }
    drag(a, x: 10)
    assert_equal "bar ba", a.selected_text
  end

  def test_double_click_selects_a_word_but_not_a_neighbouring_emoji
    a = clocked("foo\u2139\uFE0Fbar")
    2.times { click(a, x: 1) }
    assert_equal "foo", a.selected_text
  end

  def test_assigning_the_value_forgets_the_last_click
    a = clocked("foo bar")
    click(a, x: 5)
    a.value = "abc def"
    click(a, x: 5)
    assert_nil a.selection
    assert_equal [0, 5], a.cursor
  end

  def test_an_edit_forgets_the_last_click
    a = clocked("foo bar")
    click(a, x: 5)
    press(a, "x", :backspace)
    click(a, x: 5)
    assert_nil a.selection
  end

  def test_unmounting_forgets_the_last_click
    a = clocked("foo bar")
    click(a, x: 5)
    a.reset_pointer_state
    click(a, x: 5)
    assert_nil a.selection
    assert_equal [0, 5], a.cursor
  end

  def test_default_clock_is_monotonic
    a = area(value: "foo bar")
    2.times { click(a, x: 5) }
    assert_equal "bar", a.selected_text
  end
end
