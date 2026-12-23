# frozen_string_literal: true

require "test_helper"

class TestTextAreaSelection < Minitest::Test
  def key(name, **) = Thaum::KeyEvent.new(key: name, **)
  def shift(name, **) = key(name, shift: true, **)

  def area(value: "", **) = Thaum::TextArea.new(value: value, **)

  def press(area, *keys)
    keys.each { |k| area.on_key(k.is_a?(Thaum::KeyEvent) ? k : key(k)) }
    area
  end

  def mouse(area, action, x:, y:, shift: false)
    area.on_mouse(Thaum::MouseEvent.new(button: :left, action: action, x: x, y: y, abs_x: x, abs_y: y, shift: shift))
  end

  def render(area, width: 10, height: 3)
    buffer = Thaum::Rendering::Buffer.new(width: width, height: height)
    canvas = Thaum::Rendering::Canvas.new(buffer: buffer, rect: Thaum::Rect.new(x: 0, y: 0, width:, height:))
    area.render(canvas: canvas, theme: Thaum::Themes[:catppuccin_mocha])
    buffer
  end

  # Columns of row +y+ drawn as selected.
  def selected_columns(buffer, y:, width: 10)
    (0...width).select { |x| buffer.cell(x: x, y: y).style&.highlight }
  end

  # --- Readers ---

  def test_no_selection_by_default
    a = area(value: "abc")
    assert_nil a.selection
    assert_equal "", a.selected_text
  end

  def test_shift_left_selects_backwards_from_the_cursor
    a = press(area(value: "abc"), shift(:left), shift(:left))
    assert_equal ([0, 1]...[0, 3]), a.selection
    assert_equal "bc", a.selected_text
    assert_equal [0, 1], a.cursor
  end

  def test_shrinking_back_to_the_anchor_leaves_no_selection
    a = press(area(value: "abc"), shift(:left), shift(:right))
    assert_nil a.selection
  end

  def test_selection_crosses_lines_and_includes_the_break
    a = press(area(value: "ab\ncd"), shift(:up))
    assert_equal ([0, 2]...[1, 2]), a.selection
    assert_equal "\ncd", a.selected_text
  end

  def test_selection_is_ordered_when_extended_forwards
    a = press(area(value: "ab\ncd"), key(:home, ctrl: true), shift(:down), shift(:right))
    assert_equal ([0, 0]...[1, 1]), a.selection
    assert_equal "ab\nc", a.selected_text
  end

  def test_shift_home_and_end_select_to_line_edges
    a = press(area(value: "abc\ndef"), :left, shift(:home))
    assert_equal "de", a.selected_text
    press(a, shift(:end))
    assert_equal "f", a.selected_text
  end

  def test_ctrl_shift_home_selects_to_the_start
    a = press(area(value: "ab\ncd"), shift(:home, ctrl: true))
    assert_equal "ab\ncd", a.selected_text
  end

  def test_shift_page_up_extends
    a = area(value: "a\nb\nc")
    render(a) # page height comes from the last render
    press(a, shift(:page_up))
    assert_equal "a\nb\nc", a.selected_text
  end

  # --- Collapsing ---

  def test_left_collapses_to_selection_start
    a = press(area(value: "abcd"), shift(:left), shift(:left), :left)
    assert_nil a.selection
    assert_equal [0, 2], a.cursor
  end

  def test_right_collapses_to_selection_end
    a = press(area(value: "abcd"), shift(:left), shift(:left), :right)
    assert_nil a.selection
    assert_equal [0, 4], a.cursor
  end

  def test_vertical_move_clears_selection
    a = press(area(value: "ab\ncd"), shift(:left), :up)
    assert_nil a.selection
    assert_equal [0, 1], a.cursor
  end

  def test_value_writer_clears_selection
    a = press(area(value: "abc"), shift(:left))
    a.value = "xyz"
    assert_nil a.selection
  end

  # --- Replacing ---

  def test_typing_replaces_selection
    a = press(area(value: "abcd"), :left, shift(:left), shift(:left), "X")
    assert_equal "aXd", a.value
    assert_equal [0, 2], a.cursor
    assert_nil a.selection
  end

  def test_backspace_deletes_selection_only
    a = press(area(value: "ab\ncd"), shift(:up), :backspace)
    assert_equal "ab", a.value
    assert_equal [0, 2], a.cursor
  end

  def test_delete_deletes_selection_only
    a = press(area(value: "abcd"), key(:home), shift(:right), shift(:right), :delete)
    assert_equal "cd", a.value
    assert_equal [0, 0], a.cursor
  end

  def test_enter_replaces_selection
    a = press(area(value: "abcd"), :left, shift(:left), shift(:left), :enter)
    assert_equal "a\nd", a.value
  end

  def test_paste_replaces_selection
    a = press(area(value: "ab\ncd"), shift(:home, ctrl: true))
    a.on_paste(Thaum::PasteEvent.new(text: "x\ny"))
    assert_equal "x\ny", a.value
    assert_equal [1, 1], a.cursor
  end

  def test_joining_lines_after_a_click_leaves_no_selection
    a = area(value: "ab\ncd\nef")
    render(a)
    mouse(a, :press, x: 0, y: 1)
    press(a, :backspace)
    assert_nil a.selection
  end

  def test_pasted_tabs_expand_from_the_selection_start
    a = press(area(value: "abcd"), key(:home), :right, shift(:right), shift(:right), shift(:right))
    a.on_paste(Thaum::PasteEvent.new(text: "\tX"))
    assert_equal "a   X", a.value
  end

  # Deleting X first would fuse the two regional indicators into one flag,
  # and the replacement would land after it.
  def selected_between_flags = press(area(value: "🇦X🇧"), key(:home), :right, shift(:right))

  def test_typing_over_a_selection_keeps_its_place_between_graphemes_that_could_fuse
    a = press(selected_between_flags, "Y")
    assert_equal "🇦Y🇧", a.value
    assert_equal [0, 2], a.cursor
  end

  def test_enter_and_paste_over_a_selection_keep_their_place_too
    assert_equal "🇦\n🇧", press(selected_between_flags, :enter).value
    a = selected_between_flags
    a.on_paste(Thaum::PasteEvent.new(text: "YZ"))
    assert_equal "🇦YZ🇧", a.value
  end

  def test_submit_keeps_selection
    a = press(area(value: "abc"), shift(:left))
    a.define_singleton_method(:emit) { |_| nil }
    press(a, key("s", ctrl: true))
    assert_equal "c", a.selected_text
  end

  # --- Copy and cut ---

  def recording_emits(area)
    emitted = []
    area.define_singleton_method(:emit) { |e| emitted << e }
    emitted
  end

  def test_copy_keys_emit_copied_event_and_keep_the_text
    [key(:insert, ctrl: true), key("c", alt: true)].each do |copy|
      a = press(area(value: "abc"), shift(:left), shift(:left))
      emitted = recording_emits(a)
      press(a, copy)
      assert_equal [Thaum::TextArea::CopiedEvent.new(text: "bc")], emitted
      assert_equal "abc", a.value
      assert_equal "bc", a.selected_text
    end
  end

  def test_cut_keys_emit_copied_event_and_delete_the_selection
    [key(:delete, shift: true), key("x", ctrl: true)].each do |cut|
      a = press(area(value: "ab\ncd"), shift(:up))
      emitted = recording_emits(a)
      press(a, cut)
      assert_equal [Thaum::TextArea::CopiedEvent.new(text: "\ncd")], emitted
      assert_equal "ab", a.value
      assert_nil a.selection
    end
  end

  def test_copy_and_cut_keys_bubble_without_a_selection
    a = area(value: "abc")
    emitted = recording_emits(a)
    keys = [key(:insert, ctrl: true), key("c", alt: true), key("x", ctrl: true)]
    press(a, *keys)
    assert_equal keys, emitted
    assert_equal "abc", a.value
  end

  def test_shift_delete_without_a_selection_deletes_forward
    a = press(area(value: "abc"), key(:home), key(:delete, shift: true))
    assert_equal "bc", a.value
  end

  def test_copy_and_cut_keys_are_configurable
    a = area(value: "abc", copy_keys: [key("y", ctrl: true)], cut_keys: [key("k", ctrl: true)])
    press(a, shift(:left))
    emitted = recording_emits(a)
    press(a, key(:insert, ctrl: true), key("y", ctrl: true))
    assert_equal [key(:insert, ctrl: true), Thaum::TextArea::CopiedEvent.new(text: "c")], emitted
    press(a, key("k", ctrl: true))
    assert_equal "ab", a.value
  end

  # --- Mouse ---

  def test_press_and_drag_selects
    a = area(value: "abcdef\nghij")
    render(a)
    mouse(a, :press, x: 1, y: 0)
    mouse(a, :drag, x: 2, y: 1)
    assert_equal ([0, 1]...[1, 2]), a.selection
    assert_equal "bcdef\ngh", a.selected_text
  end

  def test_drag_backwards_orders_the_range
    a = area(value: "abcdef")
    render(a)
    mouse(a, :press, x: 4, y: 0)
    mouse(a, :drag, x: 1, y: 0)
    assert_equal "bcd", a.selected_text
    assert_equal [0, 1], a.cursor
  end

  def test_click_without_drag_clears_selection
    a = press(area(value: "abcdef"), shift(:left))
    render(a)
    mouse(a, :press, x: 2, y: 0)
    mouse(a, :release, x: 2, y: 0)
    assert_nil a.selection
    assert_equal [0, 2], a.cursor
  end

  def test_shift_click_extends_from_cursor
    a = area(value: "abcdef")
    render(a)
    mouse(a, :press, x: 1, y: 0)
    mouse(a, :press, x: 4, y: 0, shift: true)
    assert_equal "bcd", a.selected_text
  end

  # --- Drawing ---

  def test_selected_cells_are_highlighted_in_selection_colors
    a = press(area(value: "abcd"), :left, shift(:left), shift(:left))
    buffer = render(a)
    assert_equal [1, 2], selected_columns(buffer, y: 0)
    style = buffer.cell(x: 1, y: 0).style
    assert_equal Thaum::Themes[:catppuccin_mocha].selection, style.bg
    assert_equal Thaum::Themes[:catppuccin_mocha].selection_fg, style.fg
  end

  def test_selected_line_break_draws_one_cell_past_the_line
    a = press(area(value: "ab\ncd"), key(:home, ctrl: true), key(:right), shift(:down))
    buffer = render(a)
    assert_equal [1, 2], selected_columns(buffer, y: 0)
    assert_equal [0], selected_columns(buffer, y: 1)
  end

  def test_selection_follows_horizontal_scroll
    a = press(area(value: "abcdefghijkl"), shift(:left), shift(:left))
    buffer = render(a, width: 5, height: 1)
    # The cursor at column 10 scrolls the view to columns 6..10. "kl" is
    # selected; only "k" is in view, at x 4.
    assert_equal "ghijk", buffer.row_text(y: 0)
    assert_equal [4], selected_columns(buffer, y: 0, width: 5)
  end

  def test_selection_starting_above_the_view_draws_only_visible_rows
    a = press(area(value: "ab\ncd\nef"), key(:home, ctrl: true), shift(:down), shift(:down), shift(:right))
    buffer = render(a, height: 1)
    assert_equal "ef", buffer.row_text(y: 0).strip
    assert_equal [0], selected_columns(buffer, y: 0)
  end

  # --- Soft wrap ---

  def test_selection_draws_across_wrapped_rows
    a = press(area(value: "abcdefgh", wrap: :char), key(:home, ctrl: true), :right, :right,
              shift(:right), shift(:right), shift(:right), shift(:right))
    buffer = render(a, width: 4, height: 3)
    assert_equal "cdef", a.selected_text
    assert_equal [2, 3], selected_columns(buffer, y: 0, width: 4)
    assert_equal [0, 1], selected_columns(buffer, y: 1, width: 4)
  end

  def test_selected_break_after_a_wrapped_line_draws_on_its_last_row
    a = area(value: "abcdef\ngh", wrap: :char)
    render(a, width: 4, height: 3)
    press(a, key(:home, ctrl: true), key(:end), key(:end), :left, shift(:down))
    assert_equal "f\ng", a.selected_text
    buffer = render(a, width: 4, height: 3)
    assert_equal [], selected_columns(buffer, y: 0, width: 4)
    assert_equal [1, 2], selected_columns(buffer, y: 1, width: 4)
    assert_equal [0], selected_columns(buffer, y: 2, width: 4)
  end

  def test_drag_maps_through_wrapped_rows
    a = area(value: "abcdefgh", wrap: :char)
    render(a, width: 4, height: 3)
    mouse(a, :press, x: 1, y: 0)
    mouse(a, :drag, x: 2, y: 1)
    assert_equal ([0, 1]...[0, 6]), a.selection
  end

  def test_shift_down_extends_by_visual_row
    a = area(value: "abcdefgh", wrap: :char)
    render(a, width: 4, height: 3)
    press(a, key(:home, ctrl: true), :right, shift(:down))
    assert_equal "bcde", a.selected_text
  end

  # --- Wheel ---

  def wheel(area, direction, times = 1)
    times.times { area.on_mouse(Thaum::MouseEvent.new(button: direction, action: :scroll, abs_x: 0, abs_y: 0)) }
  end

  def tall_area = area(value: (1..20).map { |n| "line#{n}" }.join("\n"))

  def test_cut_after_the_wheel_brings_the_view_back
    a = press(tall_area, shift(:left))
    render(a)
    wheel(a, :wheel_up, 3)
    refute_equal "line20", render(a).row_text(y: 2).strip
    a.define_singleton_method(:emit) { |_| nil }
    press(a, key("x", ctrl: true))
    assert_equal "line2", render(a).row_text(y: 2).strip
  end

  def test_selecting_after_the_wheel_brings_the_view_back
    a = tall_area
    render(a)
    wheel(a, :wheel_up, 3)
    press(a, shift(:left))
    buffer = render(a)
    assert_equal "line20", buffer.row_text(y: 2).strip
    assert_equal [5], selected_columns(buffer, y: 2)
  end

  def test_collapsing_after_the_wheel_brings_the_view_back
    a = press(tall_area, shift(:left))
    render(a)
    wheel(a, :wheel_up, 3)
    press(a, :right)
    assert_equal "line20", render(a).row_text(y: 2).strip
  end

  def test_drag_keeps_selecting_after_the_wheel
    a = tall_area
    render(a)
    wheel(a, :wheel_up, 3)
    top = render(a).row_text(y: 0).strip
    mouse(a, :press, x: 0, y: 0)
    mouse(a, :drag, x: 2, y: 1)
    assert_equal "#{top}\nli", a.selected_text
  end

  def test_wide_characters_highlight_both_columns
    a = press(area(value: "aあb"), :left, shift(:left))
    buffer = render(a)
    assert_equal [1, 2], selected_columns(buffer, y: 0)
  end
end
