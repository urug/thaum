# frozen_string_literal: true

require "test_helper"
require "thaum/minitest"

class TestTextArea < Minitest::Test
  def key(name, **) = Thaum::KeyEvent.new(key: name, **)
  def paste(text) = Thaum::PasteEvent.new(text: text)

  def area(value: "", **)
    Thaum::TextArea.new(value: value, **)
  end

  def press(area, *keys)
    keys.each { |k| area.on_key(k.is_a?(Thaum::KeyEvent) ? k : key(k)) }
    area
  end

  def type(area, string)
    string.each_char { |c| area.on_key(key(c)) }
    area
  end

  def recording_emits(area)
    emitted = []
    area.define_singleton_method(:emit) { |e| emitted << e }
    emitted
  end

  def focused(area)
    area.define_singleton_method(:focused?) { true }
    area
  end

  # Renders into a fresh width x height buffer; returns [buffer, cursor].
  def render(area, width: 10, height: 3)
    buffer = Thaum::Rendering::Buffer.new(width: width, height: height)
    canvas = Thaum::Rendering::Canvas.new(buffer: buffer, rect: Thaum::Rect.new(x: 0, y: 0, width:, height:))
    area.render(canvas: canvas, theme: Thaum::Themes[:catppuccin_mocha])
    [buffer, buffer.cursor]
  end

  # --- State ---

  def test_default_is_empty_with_cursor_at_origin
    a = area
    assert_equal "", a.value
    assert_equal [0, 0], a.cursor
  end

  def test_initial_value_places_cursor_at_end_of_last_line
    a = area(value: "ab\ncde")
    assert_equal "ab\ncde", a.value
    assert_equal [1, 3], a.cursor
  end

  def test_initial_value_normalizes_crlf_and_cr
    assert_equal "a\nb\nc", area(value: "a\r\nb\rc").value
  end

  def test_clear
    a = area(value: "ab\ncd")
    a.clear
    assert_equal "", a.value
    assert_equal [0, 0], a.cursor
  end

  def test_value_setter_replaces_and_moves_cursor_to_end
    a = area(value: "x")
    a.value = "one\ntwo"
    assert_equal "one\ntwo", a.value
    assert_equal [1, 3], a.cursor
  end

  def test_value_setter_and_clear_request_a_render
    a = area(value: "x")
    renders = 0
    a.define_singleton_method(:request_render) { renders += 1 }
    a.value = "y"
    a.clear
    assert_equal 2, renders
  end

  # --- Editing ---

  def test_typing_inserts_at_cursor
    assert_equal "ab", type(area, "ab").value
  end

  def test_enter_splits_the_line
    a = press(area(value: "abcd"), :left, :left, :enter)
    assert_equal "ab\ncd", a.value
    assert_equal [1, 0], a.cursor
  end

  def test_backspace_at_line_start_joins_with_previous_line
    a = press(area(value: "ab\ncd"), :home, :backspace)
    assert_equal "abcd", a.value
    assert_equal [0, 2], a.cursor
  end

  def test_backspace_at_document_start_is_noop
    a = press(area(value: "ab"), :home, :backspace)
    assert_equal "ab", a.value
    assert_equal [0, 0], a.cursor
  end

  def test_delete_at_line_end_joins_next_line
    a = press(area(value: "ab\ncd"), :up, :end, :delete)
    assert_equal "abcd", a.value
    assert_equal [0, 2], a.cursor
  end

  def test_delete_at_document_end_is_noop
    a = press(area(value: "ab"), :delete)
    assert_equal "ab", a.value
  end

  def test_backspace_removes_whole_grapheme_cluster
    a = press(area(value: "a👍🏽"), :backspace)
    assert_equal "a", a.value
    assert_equal [0, 1], a.cursor
  end

  # --- Horizontal navigation ---

  def test_left_at_line_start_goes_to_end_of_previous_line
    a = press(area(value: "ab\ncd"), :home, :left)
    assert_equal [0, 2], a.cursor
  end

  def test_right_at_line_end_goes_to_start_of_next_line
    a = press(area(value: "ab\ncd"), :up, :end, :right)
    assert_equal [1, 0], a.cursor
  end

  def test_left_and_right_clamp_at_document_edges
    a = area(value: "ab")
    press(a, :right)
    assert_equal [0, 2], a.cursor
    press(a, :home, :left)
    assert_equal [0, 0], a.cursor
  end

  def test_home_and_end_move_within_the_line
    a = press(area(value: "ab\ncde"), :home)
    assert_equal [1, 0], a.cursor
    press(a, :end)
    assert_equal [1, 3], a.cursor
  end

  def test_ctrl_home_and_ctrl_end_move_to_document_edges
    a = press(area(value: "ab\ncde\nf"), key(:home, ctrl: true))
    assert_equal [0, 0], a.cursor
    press(a, key(:end, ctrl: true))
    assert_equal [2, 1], a.cursor
  end

  # --- Vertical navigation ---

  def test_up_and_down_keep_the_column
    a = press(area(value: "abcd\nefgh"), :left, :up)
    assert_equal [0, 3], a.cursor
    press(a, :down)
    assert_equal [1, 3], a.cursor
  end

  def test_vertical_moves_remember_the_goal_column_across_short_lines
    a = press(area(value: "abcdef\nab\nabcdef"), :up, :up, :end, :down)
    assert_equal [1, 2], a.cursor
    press(a, :down)
    assert_equal [2, 6], a.cursor
  end

  def test_horizontal_move_resets_the_goal_column
    a = press(area(value: "abcdef\nab\nabcdef"), :up, :up, :end, :down, :left, :down)
    assert_equal [2, 1], a.cursor
  end

  def test_up_on_first_line_stays_put_and_is_passed_on
    a = press(area(value: "abc\nd"), :up)
    emitted = recording_emits(a)
    press(a, :up)
    assert_equal [0, 1], a.cursor
    assert_equal [:up], emitted.map(&:key)
  end

  def test_down_on_last_line_stays_put_and_is_passed_on
    a = press(area(value: "abc"), :home)
    emitted = recording_emits(a)
    press(a, :down)
    assert_equal [0, 0], a.cursor
    assert_equal [:down], emitted.map(&:key)
  end

  def test_goal_column_is_measured_in_display_columns
    # Cursor after "ab" (column 2) moving onto "漢字" (2 cols each) lands
    # after 漢 (column 2), cluster index 1.
    a = press(area(value: "漢字\nabcd"), :home, :right, :right, :up)
    assert_equal [0, 1], a.cursor
  end

  def test_goal_column_inside_a_wide_char_lands_before_it
    # Column 1 falls inside 漢 (columns 0-1): cursor goes before it.
    a = press(area(value: "漢字\nabcd"), :home, :right, :up)
    assert_equal [0, 0], a.cursor
  end

  def test_page_down_and_up_move_by_viewport_height
    a = area(value: (1..10).to_a.join("
"))
    press(a, key(:home, ctrl: true))
    render(a, height: 3)
    press(a, :page_down)
    assert_equal 3, a.cursor[0]
    press(a, :page_up)
    assert_equal 0, a.cursor[0]
  end

  # --- Submit and bubbling ---

  # --- passing arrows on at the edges ---

  def assert_passed_on(area, event)
    emitted = recording_emits(area)
    before = [area.cursor, area.value]
    area.on_key(event)
    assert_equal 1, emitted.length
    assert_same event, emitted.first
    assert_equal before, [area.cursor, area.value]
  end

  def test_up_on_the_first_line_is_passed_on
    a = area(value: "ab\ncd")
    press(a, :up, :left) # cursor on the first line, column 0
    press(a, :right)
    assert_passed_on(a, key(:up))
  end

  def test_down_on_the_last_line_is_passed_on
    assert_passed_on(area(value: "ab\ncd"), key(:down))
  end

  def test_left_at_the_very_start_is_passed_on
    a = area(value: "ab\ncd")
    press(a, key(:home, ctrl: true))
    assert_passed_on(a, key(:left))
  end

  def test_right_at_the_very_end_is_passed_on
    assert_passed_on(area(value: "ab\ncd"), key(:right))
  end

  def test_up_and_down_with_room_to_move_are_consumed
    a = area(value: "ab\ncd\nef")
    press(a, :up)
    emitted = recording_emits(a)
    press(a, :up, :down)
    assert_empty emitted
    assert_equal [1, 2], a.cursor
  end

  def test_left_and_right_across_a_line_break_are_consumed
    a = area(value: "ab\ncd")
    press(a, :up, :home, :left, :right)
    emitted = recording_emits(a)
    press(a, :left, :right)
    assert_empty emitted
  end

  def test_left_with_a_selection_at_the_start_collapses_it_and_is_not_passed_on
    a = area(value: "abc")
    press(a, key(:home, ctrl: true), key(:right, shift: true), key(:right, shift: true))
    emitted = recording_emits(a)
    press(a, :left)
    assert_empty emitted
    assert_nil a.selection
    assert_equal [0, 0], a.cursor
  end

  def test_right_with_a_selection_at_the_end_collapses_it_and_is_not_passed_on
    a = area(value: "abc")
    press(a, :left, key(:right, shift: true))
    emitted = recording_emits(a)
    press(a, :right)
    assert_empty emitted
    assert_nil a.selection
    assert_equal [0, 3], a.cursor
  end

  def test_shift_arrows_at_the_edges_are_not_passed_on
    a = area(value: "ab")
    emitted = recording_emits(a)
    press(a, key(:right, shift: true), key(:down, shift: true))
    assert_empty emitted
    assert_equal [0, 2], a.cursor
    press(a, key(:home, ctrl: true))
    press(a, key(:left, shift: true), key(:up, shift: true))
    assert_empty emitted
    assert_equal [0, 0], a.cursor
  end

  def test_shift_down_on_the_last_line_still_goes_to_the_end_of_the_text
    a = area(value: "abc")
    press(a, key(:home, ctrl: true))
    emitted = recording_emits(a)
    press(a, key(:down, shift: true))
    assert_empty emitted
    assert_equal [0, 3], a.cursor
  end

  def test_shift_up_on_the_first_line_still_goes_to_the_start_of_the_text
    a = area(value: "abc")
    emitted = recording_emits(a)
    press(a, key(:up, shift: true))
    assert_empty emitted
    assert_equal [0, 0], a.cursor
  end

  def test_ctrl_and_alt_arrows_at_the_edges_are_not_passed_on
    a = area(value: "ab")
    emitted = recording_emits(a)
    press(a, key(:right, ctrl: true), key(:right, alt: true), key(:down, ctrl: true))
    assert_empty emitted
    press(a, key(:home, ctrl: true))
    press(a, key(:left, ctrl: true), key(:left, alt: true), key("b", alt: true), key(:up, alt: true))
    assert_empty emitted
  end

  def test_a_passed_on_arrow_neither_seals_the_typing_run_nor_scrolls
    a = area(value: "")
    type(a, "a")
    a.instance_variable_set(:@follow, false) # as the wheel leaves it
    recording_emits(a)
    press(a, :down)
    refute a.instance_variable_get(:@follow)
    type(a, "b")
    assert a.undo
    assert_equal "", a.value
  end

  def test_ctrl_s_emits_submitted_event_with_value
    a = area(value: "a\nb")
    emitted = recording_emits(a)
    press(a, key("s", ctrl: true))
    assert_equal [Thaum::TextArea::SubmittedEvent.new(value: "a\nb")], emitted
    assert_equal "a\nb", a.value
  end

  def test_alt_enter_submits_instead_of_inserting
    a = area(value: "a")
    emitted = recording_emits(a)
    press(a, key(:enter, alt: true))
    assert_equal [Thaum::TextArea::SubmittedEvent.new(value: "a")], emitted
  end

  def test_submit_keys_are_configurable
    a = area(value: "a", submit_keys: [key("d", ctrl: true)])
    emitted = recording_emits(a)
    press(a, key("s", ctrl: true), key("d", ctrl: true))
    assert_equal [key("s", ctrl: true), Thaum::TextArea::SubmittedEvent.new(value: "a")], emitted
  end

  def test_empty_submit_keys_disable_submit
    a = area(value: "a", submit_keys: [])
    emitted = recording_emits(a)
    press(a, key(:enter, alt: true))
    assert_equal [key(:enter, alt: true)], emitted
    assert_equal "a", a.value
  end

  # Shift is not a shortcut modifier here (Shift+letter inserts), so
  # Shift-Enter starts a line like Enter. Apps can make it a submit key.
  def test_shift_enter_inserts_a_newline_unless_it_is_a_submit_key
    assert_equal "a\n", press(area(value: "a"), key(:enter, shift: true)).value

    a = area(value: "a", submit_keys: [key(:enter, shift: true)])
    emitted = recording_emits(a)
    press(a, key(:enter, shift: true))
    assert_equal [Thaum::TextArea::SubmittedEvent.new(value: "a")], emitted
  end

  def test_tab_and_modified_chars_bubble_without_editing
    a = area(value: "a")
    emitted = recording_emits(a)
    keys = [key(:tab), key("x", ctrl: true), key("x", alt: true), key(:f1)]
    press(a, *keys)
    assert_equal keys, emitted
    assert_equal "a", a.value
  end

  # --- Paste ---

  def test_paste_with_newlines_inserts_lines_at_cursor
    a = press(area(value: "[]"), :left)
    a.on_paste(paste("one\r\ntwo\rthree"))
    assert_equal "[one\ntwo\nthree]", a.value
    assert_equal [2, 5], a.cursor
  end

  def test_paste_drops_control_characters
    a = area
    a.on_paste(paste("a\x03b\ec\x7Fd"))
    assert_equal "abcd", a.value
  end

  def test_paste_expands_tabs_to_the_next_tab_stop
    a = area
    a.on_paste(paste("\tx\nab\tc\nabcd\te"))
    assert_equal "    x\nab  c\nabcd    e", a.value
    assert_equal [2, 9], a.cursor
  end

  def test_paste_tab_stops_count_text_left_of_the_cursor_in_display_columns
    a = area(value: "日")
    a.on_paste(paste("\tx"))
    assert_equal "日  x", a.value
  end

  def test_paste_tab_stops_measure_a_cluster_completed_across_the_cursor_as_one
    a = area(value: "👨")
    a.on_paste(paste("‍👩‍👧\tx"))
    assert_equal "👨‍👩‍👧  x", a.value
  end

  def test_tab_width_sets_the_tab_stops
    a = area(tab_width: 8)
    a.on_paste(paste("ab\tc"))
    assert_equal "ab      c", a.value
  end

  # --- value= cleans text like paste ---

  def test_value_assignment_expands_tabs_from_the_start_of_each_line
    a = area(value: "[]")
    a.value = "\tx\nab\tc\nabcd\te\n日\tx"
    assert_equal "    x\nab  c\nabcd    e\n日  x", a.value
    assert_equal [3, 4], a.cursor
  end

  def test_value_assignment_drops_control_characters
    a = area
    a.value = "a\x03b\e[31mc\x7Fd\u0085e"
    assert_equal "ab[31mcde", a.value
  end

  def test_initial_value_is_cleaned_with_the_given_tab_width
    a = area(value: "ab\tc\x07", tab_width: 8)
    assert_equal "ab      c", a.value
  end

  def test_value_assignment_still_normalizes_line_breaks
    a = area
    a.value = "a\r\nb\rc"
    assert_equal "a\nb\nc", a.value
  end

  def test_value_with_tabs_renders_spaces_not_placeholders
    buffer, = render(area(value: "\tx"))
    assert_equal "    x", buffer.to_text_snapshot.lines.first.rstrip
  end

  def test_tab_width_must_be_a_positive_integer
    [0, -1, 2.5, "4", nil].each do |bad|
      error = assert_raises(ArgumentError) { area(tab_width: bad) }
      assert_match(/tab_width must be a positive Integer/, error.message)
    end
  end

  def test_paste_is_consumed
    a = area
    emitted = recording_emits(a)
    a.on_paste(paste("hi"))
    assert_empty emitted
  end

  # --- Rendering ---

  def test_renders_lines
    buffer, = render(area(value: "ab\ncd"), height: 3)
    assert_snapshot(actual: buffer.to_text_snapshot, name: "text_area/lines")
  end

  def test_cursor_only_when_focused
    a = area(value: "ab\ncd")
    _, cursor = render(a)
    assert_nil cursor
    _, cursor = render(focused(a))
    assert_equal [2, 1], cursor
  end

  def test_scrolls_down_to_keep_cursor_visible
    a = focused(area(value: (1..6).map { |n| "line#{n}" }.join("\n")))
    buffer, cursor = render(a, height: 3)
    assert_snapshot(actual: buffer.to_text_snapshot, name: "text_area/scrolled_to_bottom")
    assert_equal [5, 2], cursor
  end

  def test_scrolls_back_up_when_cursor_moves_above_viewport
    a = focused(area(value: (1..6).map { |n| "line#{n}" }.join("\n")))
    render(a, height: 3)
    press(a, key(:home, ctrl: true))
    buffer, cursor = render(a, height: 3)
    assert_equal "line1     ", buffer.row_text(y: 0)
    assert_equal [0, 0], cursor
  end

  def test_scroll_position_is_sticky_while_cursor_stays_in_view
    a = focused(area(value: (1..6).map { |n| "line#{n}" }.join("\n")))
    render(a, height: 3)
    press(a, :up)
    buffer, cursor = render(a, height: 3)
    assert_equal "line4     ", buffer.row_text(y: 0)
    assert_equal [5, 1], cursor
  end

  # One horizontal offset for the whole view, as in a non-wrapping editor:
  # "short" ends before column 6, so its row is blank.
  def test_scrolls_horizontally_to_keep_cursor_visible
    a = focused(area(value: "short\nabcdefghijklmno"))
    buffer, cursor = render(a, width: 10, height: 2)
    assert_snapshot(actual: buffer.to_text_snapshot, name: "text_area/scrolled_right")
    assert_equal [9, 1], cursor
  end

  def test_zero_sized_region_sets_no_cursor
    a = focused(area(value: "ab\ncd"))
    [[0, 3], [3, 0]].each do |width, height|
      buffer = Thaum::Rendering::Buffer.new(width: 10, height: 3)
      canvas = Thaum::Rendering::Canvas.new(buffer:, rect: Thaum::Rect.new(x: 5, y: 1, width:, height:))
      a.render(canvas: canvas, theme: Thaum::Themes[:catppuccin_mocha])
      assert_nil buffer.cursor, "#{width}x#{height} region must not place the cursor"
    end
  end

  def test_cursor_after_wide_characters
    _, cursor = render(focused(area(value: "漢字😀")), width: 10, height: 1)
    assert_equal [6, 0], cursor
  end

  def test_horizontal_scroll_keeps_wide_chars_aligned
    # 6 wide chars = 12 cols in a 10-wide viewport, cursor at the end.
    # The window starts at column 3, inside あ-pair "い" (cols 2-3); it is
    # dropped and the next char draws at its true column.
    a = focused(area(value: "あいうえおか"))
    buffer, cursor = render(a, width: 10, height: 1)
    assert_equal [9, 0], cursor
    assert_equal " うえおか ", buffer.row_text(y: 0)
  end

  # --- Mouse ---

  def click(area, x:, y:)
    area.on_mouse(Thaum::MouseEvent.new(button: :left, action: :press, x: x, y: y, abs_x: x, abs_y: y))
  end

  def test_click_places_cursor
    a = area(value: "abc\ndefgh")
    render(a)
    click(a, x: 2, y: 0)
    assert_equal [0, 2], a.cursor
  end

  def test_click_past_line_end_goes_to_line_end_and_below_text_to_last_line
    a = area(value: "abc\nde")
    render(a, height: 5)
    click(a, x: 8, y: 0)
    assert_equal [0, 3], a.cursor
    click(a, x: 1, y: 4)
    assert_equal [1, 1], a.cursor
  end

  def test_click_accounts_for_scroll_and_wide_chars
    a = focused(area(value: (1..5).map { |n| "漢字#{n}" }.join("\n")))
    render(a, height: 2) # shows lines 4-5
    click(a, x: 3, y: 0) # column 3 is the right half of 字 on line 4
    assert_equal [3, 1], a.cursor
  end

  # --- Wheel ---

  def wheel(area, direction, times: 1)
    times.times do
      event = Thaum::MouseEvent.new(button: :"wheel_#{direction}", action: :scroll, x: 0, y: 0, abs_x: 0, abs_y: 0)
      area.on_mouse(event)
    end
    area
  end

  def ten_lines = (0..9).map { |n| "line#{n}" }.join("\n")

  def top_line(buffer) = buffer.row_text(y: 0).rstrip

  def test_wheel_is_consumed
    a = area(value: ten_lines)
    emitted = recording_emits(a)
    wheel(a, :up)
    wheel(a, :down)
    assert_empty emitted
  end

  def test_horizontal_wheel_bubbles_without_scrolling
    a = area(value: ten_lines)
    emitted = recording_emits(a)
    buffer, = render(wheel(wheel(a, :left), :right))

    assert_equal "line7", top_line(buffer)
    assert_equal %i[wheel_left wheel_right], emitted.map(&:button)
  end

  def test_wheel_up_scrolls_the_view_without_moving_the_cursor
    a = area(value: ten_lines)
    render(a) # cursor on line 9: shows 7-9
    buffer, = render(wheel(a, :up))
    assert_equal "line4", top_line(buffer)
    assert_equal [9, 5], a.cursor
  end

  def test_wheel_down_scrolls_the_view_without_moving_the_cursor
    a = press(area(value: ten_lines), key(:home, ctrl: true))
    render(a)
    buffer, = render(wheel(a, :down))
    assert_equal "line3", top_line(buffer)
    assert_equal [0, 0], a.cursor
  end

  def test_wheel_stops_at_the_first_line
    a = area(value: ten_lines)
    render(a)
    buffer, = render(wheel(a, :up, times: 4))
    assert_equal "line0", top_line(buffer)
  end

  def test_wheel_down_after_overshooting_the_first_line
    a = area(value: ten_lines)
    render(a)
    buffer, = render(wheel(wheel(a, :up, times: 4), :down))
    assert_equal "line3", top_line(buffer)
  end

  def test_a_taller_view_after_wheeling_still_ends_at_the_last_line
    a = press(area(value: ten_lines), key(:home, ctrl: true))
    render(a)
    wheel(a, :down, times: 4)
    buffer, = render(a, height: 5)
    assert_equal "line5", top_line(buffer)
  end

  def test_click_after_wheeling_places_the_cursor_in_the_scrolled_view
    a = press(area(value: ten_lines), key(:home, ctrl: true))
    render(a)
    render(wheel(a, :down))
    click(a, x: 2, y: 1)
    assert_equal [4, 2], a.cursor
  end

  def test_wheel_stops_at_the_last_page
    a = press(area(value: ten_lines), key(:home, ctrl: true))
    render(a)
    buffer, = render(wheel(a, :down, times: 4))
    assert_equal "line7", top_line(buffer)
  end

  def test_wheel_up_and_back_down_after_stopping_at_the_last_page
    a = press(area(value: ten_lines), key(:home, ctrl: true))
    render(a)
    buffer, = render(wheel(wheel(a, :down, times: 4), :up))
    assert_equal "line4", top_line(buffer)
  end

  def test_wheeled_cursor_out_of_view_is_hidden
    a = focused(area(value: ten_lines))
    render(a)
    _, cursor = render(wheel(a, :up, times: 3))
    assert_nil cursor
  end

  def test_a_cursor_key_after_wheeling_scrolls_back_to_the_cursor
    a = area(value: ten_lines)
    render(a)
    wheel(a, :up, times: 3)
    buffer, = render(press(a, :left))
    assert_equal "line7", top_line(buffer)
  end

  def test_typing_after_wheeling_scrolls_back_to_the_cursor
    a = area(value: ten_lines)
    render(a)
    wheel(a, :up, times: 3)
    buffer, = render(type(a, "x"))
    assert_equal "line7", top_line(buffer)
  end

  def test_paste_after_wheeling_scrolls_back_to_the_cursor
    a = area(value: ten_lines)
    render(a)
    wheel(a, :up, times: 3)
    a.on_paste(paste("x"))
    buffer, = render(a)
    assert_equal "line7", top_line(buffer)
  end

  def test_setting_the_value_after_wheeling_scrolls_back_to_the_cursor
    a = area(value: ten_lines)
    render(a)
    wheel(a, :up, times: 3)
    a.value = ten_lines
    buffer, = render(a)
    assert_equal "line7", top_line(buffer)
  end

  def test_a_click_after_wheeling_scrolls_back_to_the_cursor
    a = focused(area(value: "#{"s\n" * 9}#{'x' * 30}"))
    render(a) # cursor at the end of the long last line: scrolled right
    wheel(a, :up)
    click(a, x: 0, y: 0) # line 4 is shorter than the horizontal scroll
    _, cursor = render(a)
    assert_equal [4, 1], a.cursor
    assert_equal [0, 0], cursor # hidden if the view stayed scrolled right
  end

  def test_a_bubbled_key_after_wheeling_keeps_the_scroll
    a = area(value: ten_lines)
    recording_emits(a)
    render(a)
    wheel(a, :up, times: 3)
    buffer, = render(press(a, :tab))
    assert_equal "line0", top_line(buffer)
  end
end
