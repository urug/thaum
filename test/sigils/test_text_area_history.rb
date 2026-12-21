# frozen_string_literal: true

require "test_helper"

# TextArea::History on its own: plain arrays of lines and opaque cursor
# states, no TextArea.
class TestTextAreaHistory < Minitest::Test
  def setup
    @now = 0.0
  end

  def history(**) = Thaum::TextArea::History.new(clock: -> { @now }, **)

  # Applies an edit to +lines+ the way TextArea does, replacing +count+
  # lines from +row+ with +after+, and records it.
  def edit(history, lines, row:, count:, after:, kind:, state_before:, state_after:)
    before = lines[row, count]
    lines[row, count] = after
    history.record(row: row, before: before, after: after, kind: kind,
                   state_before: state_before, state_after: state_after)
  end

  def test_starts_empty
    h = history
    refute h.can_undo?
    refute h.can_redo?
    assert_nil h.undo(["x"])
    assert_nil h.redo(["x"])
  end

  def test_undo_restores_the_lines_and_returns_the_state_before
    h = history
    lines = %w[ab cd]
    edit(h, lines, row: 1, count: 1, after: %w[cxd], kind: :paste, state_before: :s0, state_after: :s1)

    assert h.can_undo?
    assert_equal :s0, h.undo(lines)
    assert_equal %w[ab cd], lines
    refute h.can_undo?
  end

  def test_redo_reapplies_the_undone_step_and_returns_the_state_after
    h = history
    lines = %w[ab cd]
    edit(h, lines, row: 0, count: 2, after: %w[abcd], kind: :backspace, state_before: :s0, state_after: :s1)
    h.undo(lines)

    assert h.can_redo?
    assert_equal :s1, h.redo(lines)
    assert_equal %w[abcd], lines
    refute h.can_redo?
    assert h.can_undo?
  end

  def test_a_new_edit_clears_redo
    h = history
    lines = %w[a]
    edit(h, lines, row: 0, count: 1, after: %w[ab], kind: :paste, state_before: :s0, state_after: :s1)
    h.undo(lines)
    edit(h, lines, row: 0, count: 1, after: %w[ac], kind: :paste, state_before: :s0, state_after: :s2)

    refute h.can_redo?
    assert_nil h.redo(lines)
    assert_equal %w[ac], lines
  end

  # Types +text+ one character at a time at the end of line +row+, the
  # cursor state being [row, length].
  def type(history, lines, text, row: 0, kind: :type)
    text.each_char do |c|
      before = [row, lines[row].length]
      edit(history, lines, row: row, count: 1, after: [lines[row] + c], kind: kind,
                           state_before: before, state_after: [row, lines[row].length + 1])
    end
  end

  def undo_all(history, lines)
    count = 0
    count += 1 while history.undo(lines)
    count
  end

  # --- Coalescing ---

  def test_a_run_of_typing_is_one_step
    h = history
    lines = [+"x"]
    type(h, lines, "abc")

    assert_equal [0, 1], h.undo(lines)
    assert_equal %w[x], lines
    refute h.can_undo?
    assert_equal [0, 4], h.redo(lines)
    assert_equal %w[xabc], lines
  end

  def test_a_run_of_backspaces_is_one_step_even_across_a_line_join
    h = history
    lines = %w[ab cd]
    edit(h, lines, row: 1, count: 1, after: %w[d], kind: :backspace, state_before: [1, 1], state_after: [1, 0])
    edit(h, lines, row: 0, count: 2, after: %w[abd], kind: :backspace, state_before: [1, 0], state_after: [0, 2])
    edit(h, lines, row: 0, count: 1, after: %w[ad], kind: :backspace, state_before: [0, 2], state_after: [0, 1])

    assert_equal [1, 1], h.undo(lines)
    assert_equal %w[ab cd], lines
    refute h.can_undo?
    assert_equal [0, 1], h.redo(lines)
    assert_equal %w[ad], lines
  end

  def test_a_different_kind_starts_a_new_step
    h = history
    lines = [+""]
    type(h, lines, "ab")
    edit(h, lines, row: 0, count: 1, after: %w[a], kind: :backspace, state_before: [0, 2], state_after: [0, 1])
    type(h, lines, "c")

    assert_equal 3, undo_all(h, lines)
    assert_equal [""], lines
  end

  def test_paste_and_replace_never_coalesce
    h = history
    lines = [+""]
    type(h, lines, "ab", kind: :paste)
    type(h, lines, "cd", kind: :replace)

    assert_equal 4, undo_all(h, lines)
  end

  def test_a_pause_ends_the_run
    h = history(pause: 1.0)
    lines = [+""]
    type(h, lines, "ab")
    @now += 1.0
    type(h, lines, "c") # a pause of exactly the limit still runs on
    @now += 1.01
    type(h, lines, "d")

    assert_equal 2, undo_all(h, lines)
  end

  def test_seal_ends_the_run
    h = history
    lines = [+""]
    type(h, lines, "ab")
    h.seal
    type(h, lines, "cd")

    assert_equal 2, undo_all(h, lines)
  end

  def test_an_edit_somewhere_else_ends_the_run
    h = history
    lines = [+"", +""]
    type(h, lines, "ab", row: 0)
    type(h, lines, "cd", row: 1)

    assert_equal 2, undo_all(h, lines)
    assert_equal ["", ""], lines
  end

  def test_typing_after_an_undo_starts_a_new_step
    h = history
    lines = [+""]
    type(h, lines, "ab")
    h.undo(lines)
    h.redo(lines)
    type(h, lines, "c")

    assert_equal 2, undo_all(h, lines)
  end

  # States are opaque to History, so it checks the lines touch itself: a
  # step whose lines lie apart from the last one's can't be merged into it.
  def test_edits_to_lines_apart_never_merge_whatever_the_states_say
    h = history
    lines = %w[a b c]
    edit(h, lines, row: 0, count: 1, after: %w[ax], kind: :type, state_before: :s, state_after: :s)
    edit(h, lines, row: 2, count: 1, after: %w[cx], kind: :type, state_before: :s, state_after: :s)

    assert_equal 2, undo_all(h, lines)
    assert_equal %w[a b c], lines
  end

  # --- Limit and clear ---

  def test_keeps_at_most_limit_steps_dropping_the_oldest
    h = history(limit: 3)
    lines = [+""]
    type(h, lines, "abcde", kind: :paste)

    assert_equal 3, undo_all(h, lines)
    assert_equal %w[ab], lines
  end

  def test_default_limit_is_100_steps
    h = history
    lines = [+""]
    type(h, lines, "x" * 101, kind: :paste)

    assert_equal 100, undo_all(h, lines)
  end

  def test_clear_forgets_both_stacks
    h = history
    lines = [+""]
    type(h, lines, "ab", kind: :paste)
    h.undo(lines)
    h.clear

    refute h.can_undo?
    refute h.can_redo?
  end

  def test_clear_ends_the_run
    h = history
    lines = [+""]
    type(h, lines, "a")
    h.clear
    type(h, lines, "b")

    assert_equal 1, undo_all(h, lines)
    assert_equal %w[a], lines
  end
end
