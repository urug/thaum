# frozen_string_literal: true

require "test_helper"
require "thaum/minitest"

# TextArea with wrap: :char / :word. wrap: :none is covered by
# test_text_area.rb, which must keep passing unchanged.
class TestTextAreaWrap < Minitest::Test
  def key(name, **) = Thaum::KeyEvent.new(key: name, **)

  def area(value: "", wrap: :char, **)
    focused(Thaum::TextArea.new(value: value, wrap: wrap, **))
  end

  def press(area, *keys)
    keys.each { |k| area.on_key(k.is_a?(Thaum::KeyEvent) ? k : key(k)) }
    area
  end

  def focused(area)
    area.define_singleton_method(:focused?) { true }
    area
  end

  def render(area, width:, height: 4)
    buffer = Thaum::Rendering::Buffer.new(width: width, height: height)
    canvas = Thaum::Rendering::Canvas.new(buffer: buffer, rect: Thaum::Rect.new(x: 0, y: 0, width:, height:))
    area.render(canvas: canvas, theme: Thaum::Themes[:catppuccin_mocha])
    [buffer, buffer.cursor]
  end

  def rows(buffer) = (0...buffer.height).map { |y| buffer.row_text(y: y) }

  def click(area, x:, y:)
    area.on_mouse(Thaum::MouseEvent.new(button: :left, action: :press, x: x, y: y, abs_x: x, abs_y: y))
  end

  def recording_emits(area)
    emitted = []
    area.define_singleton_method(:emit) { |e| emitted << e }
    emitted
  end

  def test_up_on_a_wrapped_first_line_moves_within_it_before_passing_on
    a = area(value: "abcdefghij")
    render(a, width: 4)
    emitted = recording_emits(a)
    press(a, :up, :up) # row 3 -> row 2 -> row 1
    assert_equal [0, 2], a.cursor
    assert_empty emitted
    event = key(:up)
    a.on_key(event)
    assert_equal 1, emitted.length
    assert_same event, emitted.first
    assert_equal [0, 2], a.cursor
  end

  def test_down_on_a_wrapped_last_line_moves_within_it_before_passing_on
    a = area(value: "abcdefghij")
    render(a, width: 4)
    press(a, key(:home, ctrl: true))
    emitted = recording_emits(a)
    press(a, :down, :down)
    assert_equal [0, 8], a.cursor
    assert_empty emitted
    event = key(:down)
    a.on_key(event)
    assert_equal 1, emitted.length
    assert_same event, emitted.first
    assert_equal [0, 8], a.cursor
  end

  def test_down_on_the_first_row_of_a_wrapped_line_with_a_line_after_is_consumed
    a = area(value: "abcdefgh\nz")
    render(a, width: 4)
    press(a, key(:home, ctrl: true))
    emitted = recording_emits(a)
    press(a, :down, :down, :down)
    assert_empty emitted
    assert_equal [1, 0], a.cursor
  end

  def test_rejects_an_unknown_wrap_mode
    assert_raises(ArgumentError) { Thaum::TextArea.new(wrap: :soft) }
  end

  def test_wrap_reader_and_setter
    a = area(value: "abcdefghij", wrap: :none)
    assert_equal :none, a.wrap
    render(a, width: 4, height: 3)
    a.wrap = :char
    assert_equal :char, a.wrap
    buffer, = render(a, width: 4, height: 3)
    assert_equal ["abcd", "efgh", "ij  "], rows(buffer)
    assert_equal "abcdefghij", a.value
  end

  def test_switching_wrap_off_scrolls_sideways_again
    a = area(value: "abcdefghij")
    render(a, width: 4)
    a.wrap = :none
    buffer, cursor = render(a, width: 4, height: 1)
    assert_equal ["hij "], rows(buffer)
    assert_equal [3, 0], cursor
  end

  def test_wrap_setter_rejects_an_unknown_mode_and_requests_a_render
    a = area
    redraws = 0
    a.define_singleton_method(:request_redraw) { redraws += 1 }
    a.wrap = :word
    assert_equal 1, redraws
    assert_raises(ArgumentError) { a.wrap = :soft }
    assert_equal :word, a.wrap
  end

  # --- Char wrap ---

  def test_char_wrap_breaks_long_lines_at_the_view_width
    buffer, cursor = render(area(value: "abcdefghij\nxy"), width: 4)
    assert_equal ["abcd", "efgh", "ij  ", "xy  "], rows(buffer)
    assert_equal [2, 3], cursor
  end

  def test_char_wrap_never_scrolls_horizontally
    a = area(value: "abcdefghij")
    buffer, cursor = render(a, width: 4)
    assert_equal ["abcd", "efgh", "ij  ", "    "], rows(buffer)
    assert_equal [2, 2], cursor
  end

  # The end-of-line cursor needs a cell: a line whose last row is full
  # gets an empty row after it.
  def test_full_last_row_gets_an_empty_row_for_the_cursor
    buffer, cursor = render(area(value: "abcdefgh\nz"), width: 4)
    assert_equal ["abcd", "efgh", "    ", "z   "], rows(buffer)
    assert_equal [1, 3], cursor
  end

  def test_cursor_at_end_of_full_line_sits_on_the_empty_row
    a = area(value: "abcdefgh")
    _, cursor = render(a, width: 4)
    assert_equal [0, 2], cursor
  end

  def test_wide_char_never_splits_across_rows
    # "a漢" is 3 columns; 字 needs 2, so it starts the next row.
    buffer, cursor = render(area(value: "a漢字b"), width: 4, height: 2)
    assert_equal ["a漢 ", "字b "], rows(buffer) # row_text skips the wide char's second cell
    assert_equal [3, 1], cursor
  end

  def test_wide_char_in_a_view_narrower_than_it_still_takes_a_row
    a = area(value: "漢字")
    render(a, width: 1, height: 3)
    press(a, key(:home, ctrl: true), :down)
    assert_equal [0, 1], a.cursor
  end

  # --- Word wrap ---

  def test_word_wrap_breaks_after_whitespace
    buffer, = render(area(value: "hello big world", wrap: :word), width: 8, height: 3)
    assert_equal ["hello   ", "big     ", "world   "], rows(buffer)
  end

  def test_word_wrap_lets_a_space_hang_past_the_edge
    buffer, = render(area(value: "abcd efg", wrap: :word), width: 4, height: 2)
    assert_equal ["abcd", "efg "], rows(buffer)
  end

  # End on "abcd " stops before the hanging space, at column 4: one past
  # the view. The cursor is drawn in the last column instead.
  def test_cursor_in_hanging_whitespace_stays_in_the_view
    a = area(value: "abcd efg", wrap: :word)
    render(a, width: 4, height: 2)
    press(a, key(:home, ctrl: true), :end)
    _, cursor = render(a, width: 4, height: 2)
    assert_equal [0, 4], a.cursor
    assert_equal [3, 0], cursor
  end

  def test_word_wrap_char_breaks_a_word_wider_than_the_view
    buffer, = render(area(value: "abcdefghij kl", wrap: :word), width: 4, height: 4)
    assert_equal ["abcd", "efgh", "ij  ", "kl  "], rows(buffer)
  end

  # After breaking at the space, "abc" + 漢 is still 5 columns: 漢 must
  # start its own row rather than be clipped off the end of "abc".
  def test_word_wrap_char_breaks_a_carried_word_that_still_does_not_fit
    buffer, = render(area(value: " abc漢z", wrap: :word), width: 4, height: 3)
    assert_equal ["", "abc", "漢z"], rows(buffer).map(&:rstrip)
  end

  def test_word_wrap_keeps_every_character
    a = area(value: "a  b   c", wrap: :word)
    render(a, width: 3)
    assert_equal "a  b   c", a.value
    press(a, key(:home, ctrl: true))
    8.times { press(a, :right) }
    assert_equal [0, 8], a.cursor
  end

  # --- Vertical movement ---

  def test_up_and_down_move_by_visual_row
    a = area(value: "abcdefghij")
    render(a, width: 4)
    press(a, :up)
    assert_equal [0, 6], a.cursor
    press(a, :up)
    assert_equal [0, 2], a.cursor
    press(a, :down, :down)
    assert_equal [0, 10], a.cursor
  end

  # A key can arrive before the first paint: with no width yet, each
  # logical line counts as one row.
  def test_vertical_move_before_the_first_render_moves_by_line
    a = area(value: "abcdefghij\nxy")
    press(a, :up)
    assert_equal [0, 2], a.cursor
    press(a, :end, :down)
    assert_equal [1, 2], a.cursor
  end

  def test_goal_column_survives_a_short_visual_row
    a = area(value: "abcdefghij\nwxyz")
    render(a, width: 4)
    press(a, key(:home, ctrl: true), :right, :right, :right)
    press(a, :down, :down)
    assert_equal [0, 10], a.cursor # row "ij" is shorter: its end
    press(a, :down)
    assert_equal [1, 3], a.cursor
    press(a, :up, :up)
    assert_equal [0, 7], a.cursor
  end

  def test_goal_column_is_in_display_columns_across_rows
    # Rows: "ab漢" (cols 0-3), "字cd". Cursor after "ab" (col 2) moves
    # down onto 字 (cols 0-1): column 2 lands after it.
    a = area(value: "ab漢字cd")
    render(a, width: 4)
    press(a, key(:home, ctrl: true), :right, :right, :down)
    assert_equal [0, 4], a.cursor
  end

  def test_vertical_move_stays_on_a_row_that_is_not_the_lines_last
    # Rows: "hello ", "big ", "world". From the end of "world" (col 5),
    # the "big " row is 4 wide: the cursor goes before its trailing space
    # rather than to its end, which is the start of the next row.
    a = area(value: "hello big world", wrap: :word)
    render(a, width: 8)
    press(a, :up)
    assert_equal [0, 9], a.cursor
    press(a, :up)
    assert_equal [0, 5], a.cursor
  end

  def test_page_down_moves_by_visual_rows
    a = area(value: "abcdefghijklmnopqrst")
    render(a, width: 4, height: 2)
    press(a, key(:home, ctrl: true), :right, :page_down)
    assert_equal [0, 9], a.cursor
  end

  # --- Home / End ---

  def test_home_goes_to_visual_row_start_then_line_start
    a = area(value: "abcdefghij")
    render(a, width: 4)
    press(a, :up) # col 6
    press(a, :home)
    assert_equal [0, 4], a.cursor
    press(a, :home)
    assert_equal [0, 0], a.cursor
  end

  def test_end_goes_to_visual_row_end_then_line_end
    a = area(value: "abcdefghij")
    render(a, width: 4)
    press(a, key(:home, ctrl: true), :end)
    assert_equal [0, 3], a.cursor # before "d": the row's end is the next row's start
    press(a, :end)
    assert_equal [0, 10], a.cursor
  end

  def test_end_on_the_lines_last_row_goes_to_line_end
    a = area(value: "abcdefghij")
    render(a, width: 4)
    press(a, :left, :left, :end)
    assert_equal [0, 10], a.cursor
  end

  # --- Scrolling ---

  def test_scrolls_by_visual_rows_to_keep_cursor_visible
    a = area(value: "abcdefghij")
    buffer, cursor = render(a, width: 4, height: 2)
    assert_equal ["efgh", "ij  "], rows(buffer)
    assert_equal [2, 1], cursor
    press(a, key(:home, ctrl: true))
    buffer, cursor = render(a, width: 4, height: 2)
    assert_equal %w[abcd efgh], rows(buffer)
    assert_equal [0, 0], cursor
  end

  def test_click_maps_a_visual_position_to_line_and_cluster
    a = area(value: "abcdefghij\nxy")
    render(a, width: 4)
    click(a, x: 1, y: 1)
    assert_equal [0, 5], a.cursor
    click(a, x: 3, y: 2) # past the end of the line's last row
    assert_equal [0, 10], a.cursor
    click(a, x: 0, y: 3)
    assert_equal [1, 0], a.cursor
  end

  def test_click_past_the_end_of_a_wrapped_row_stays_on_it
    a = area(value: "hello big world", wrap: :word)
    render(a, width: 8)
    click(a, x: 7, y: 1)
    assert_equal [0, 9], a.cursor
  end

  def test_click_accounts_for_vertical_scroll_in_rows
    a = area(value: "abcdefghij")
    render(a, width: 4, height: 2) # shows rows "efgh", "ij"
    click(a, x: 1, y: 0)
    assert_equal [0, 5], a.cursor
  end

  def wheel(area, direction)
    area.on_mouse(Thaum::MouseEvent.new(button: :"wheel_#{direction}", action: :scroll, x: 0, y: 0, abs_x: 0, abs_y: 0))
  end

  # Rows: abcd efgh (empty) ijkl mnop (empty) qrst (empty). One notch is
  # WHEEL_STEP (3) visual rows, and the last page ends at the last row.
  def test_wheel_scrolls_by_visual_rows
    a = area(value: "abcdefgh\nijklmnop\nqrst")
    press(a, key(:home, ctrl: true))
    render(a, width: 4, height: 2)
    wheel(a, :down)
    buffer, = render(a, width: 4, height: 2)
    assert_equal %w[ijkl mnop], rows(buffer)
    wheel(a, :down)
    buffer, cursor = render(a, width: 4, height: 2)
    assert_equal ["qrst", "    "], rows(buffer)
    assert_nil cursor, "the cursor is scrolled out of view"
    wheel(a, :down)
    buffer, = render(a, width: 4, height: 2)
    assert_equal ["qrst", "    "], rows(buffer) # clamped at the last page
    wheel(a, :up)
    buffer, = render(a, width: 4, height: 2)
    assert_equal %w[ijkl mnop], rows(buffer)
  end

  # The wheel stops render from following the cursor; turning wrap on
  # must still drop the horizontal scroll a :none view had.
  def test_enabling_wrap_after_the_wheel_drops_the_horizontal_scroll
    a = area(value: "abcdefghijkl", wrap: :none)
    render(a, width: 4, height: 3) # scrolled right to the cursor
    wheel(a, :down)
    a.wrap = :char
    buffer, = render(a, width: 4, height: 3)
    assert_equal %w[abcd efgh ijkl], rows(buffer)
    click(a, x: 1, y: 0)
    assert_equal [0, 1], a.cursor
  end

  # --- Recompute ---

  def test_resize_rewraps
    a = area(value: "abcdefghij")
    render(a, width: 4)
    buffer, cursor = render(a, width: 6, height: 2)
    assert_equal ["abcdef", "ghij  "], rows(buffer)
    assert_equal [4, 1], cursor
  end

  def test_editing_rewraps
    a = area(value: "abc")
    render(a, width: 4)
    press(a, "d", "e")
    buffer, cursor = render(a, width: 4, height: 2)
    assert_equal ["abcd", "e   "], rows(buffer)
    assert_equal [1, 1], cursor
  end

  def test_resize_keeps_the_top_line_in_view
    # At width 9 the view shows lines "cccccccc" and "dd". Narrowing to 4
    # must keep line "c" at the top, not the old global row number (2),
    # which is now the tail of line "a".
    a = area(value: "aaaaaaaa\nbbbbbbbb\ncccccccc\ndd")
    render(a, width: 9, height: 2)
    press(a, :up)
    buffer, = render(a, width: 4, height: 2)
    assert_equal %w[cccc cccc], rows(buffer)
  end
end
