# frozen_string_literal: true

require "test_helper"
require "stringio"
require "thaum/minitest"

class TestMultiSelect < Minitest::Test
  def buffer = @buffer ||= Thaum::Rendering::Buffer.new(width: 14, height: 4)

  def canvas
    @canvas ||= Thaum::Rendering::Canvas.new(buffer: buffer,
                                             rect: Thaum::Rect.new(x: 0, y: 0, width: 14, height: 4))
  end

  def theme = Thaum::Themes[:catppuccin_mocha]

  # What a terminal of this capability is sent for the rendered buffer.
  def terminal_output(capability)
    out = StringIO.new
    Thaum::Rendering::Renderer.new(output: out, capability: capability).present(buffer)
    out.string
  end

  def key(name, **mods) = Thaum::KeyEvent.new(key: name, **mods)

  def capture_emits(sigil)
    emitted = []
    sigil.define_singleton_method(:emit) { |e| emitted << e }
    emitted
  end

  # --- State ---

  def test_starts_with_nothing_checked_and_cursor_on_first_item
    m = Thaum::MultiSelect.new(items: %w[a b c])
    assert_equal %w[a b c], m.items
    assert_equal [], m.checked
    assert_equal [], m.value
    assert_equal 0, m.cursor
  end

  def test_initial_checks_are_kept_in_list_order
    m = Thaum::MultiSelect.new(items: %w[a b c d], checked: [3, 1])
    assert_equal [1, 3], m.checked
    assert_equal %w[b d], m.value
    assert m.checked?(1)
    refute m.checked?(0)
  end

  def test_out_of_range_cursor_is_clamped
    assert_equal 2, Thaum::MultiSelect.new(items: %w[a b c], cursor: 9).cursor
    assert_equal 0, Thaum::MultiSelect.new(items: %w[a b c], cursor: -1).cursor
    assert_equal 0, Thaum::MultiSelect.new(items: [], cursor: 3).cursor
  end

  def test_out_of_range_check_raises
    assert_raises(ArgumentError) { Thaum::MultiSelect.new(items: %w[a b c], checked: [3]) }
    assert_raises(ArgumentError) { Thaum::MultiSelect.new(items: %w[a b c], checked: [-1]) }
  end

  def test_checked_writer_sets_the_checks_without_emitting
    m = Thaum::MultiSelect.new(items: %w[a b c])
    emitted = capture_emits(m)
    redraws = 0
    m.define_singleton_method(:request_redraw) { redraws += 1 }
    m.checked = [2, 0, 2]
    assert_equal [0, 2], m.checked
    assert_equal 1, redraws
    assert_empty emitted
    assert_raises(ArgumentError) { m.checked = [3] }
  end

  # --- Navigation ---

  def test_up_at_the_first_item_is_passed_on
    r = Thaum::MultiSelect.new(items: %w[a b c])
    emitted = capture_emits(r)
    up = key(:up)
    r.on_key(up)
    assert_equal [up], emitted
    assert_same up, emitted.first
    assert_equal 0, r.cursor
  end

  def test_down_at_the_last_item_is_passed_on
    r = Thaum::MultiSelect.new(items: %w[a b c], cursor: 2)
    emitted = capture_emits(r)
    down = key(:down)
    r.on_key(down)
    assert_same down, emitted.first
    assert_equal 1, emitted.size
    assert_equal 2, r.cursor
  end

  def test_an_arrow_that_can_move_is_not_passed_on
    r = Thaum::MultiSelect.new(items: %w[a b c], cursor: 1)
    emitted = capture_emits(r)
    r.on_key(key(:down))
    r.on_key(key(:up))
    r.on_key(key(:up))
    assert_empty emitted
    assert_equal 0, r.cursor
  end

  def test_arrows_on_an_empty_list_are_passed_on
    r = Thaum::MultiSelect.new(items: [])
    emitted = capture_emits(r)
    r.on_key(key(:up))
    r.on_key(key(:down))
    assert_equal %i[up down], emitted.map(&:key)
  end

  def test_page_down_at_the_end_still_clamps
    r = Thaum::MultiSelect.new(items: %w[a b c], cursor: 2)
    emitted = capture_emits(r)
    r.on_key(key(:page_down))
    r.on_key(key(:end))
    assert_empty emitted
    assert_equal 2, r.cursor
  end

  def test_shift_arrow_at_an_edge_still_clamps
    r = Thaum::MultiSelect.new(items: %w[a b c])
    emitted = capture_emits(r)
    r.on_key(key(:up, shift: true))
    assert_empty emitted
    assert_equal 0, r.cursor
  end

  def test_arrows_home_end_and_page_keys_move_the_cursor
    m = Thaum::MultiSelect.new(items: (0..24).map(&:to_s))
    m.on_key(key(:down))
    assert_equal 1, m.cursor
    m.on_key(key(:up))
    m.on_key(key(:up))
    assert_equal 0, m.cursor
    m.on_key(key(:end))
    assert_equal 24, m.cursor
    m.on_key(key(:page_up))
    assert_equal 14, m.cursor
    m.on_key(key(:home))
    assert_equal 0, m.cursor
    3.times { m.on_key(key(:page_down)) }
    assert_equal 24, m.cursor
  end

  def test_moving_does_not_check
    m = Thaum::MultiSelect.new(items: %w[a b c])
    emitted = capture_emits(m)
    m.on_key(key(:down))
    assert_equal [], m.checked
    assert_empty emitted
  end

  def test_unhandled_key_propagates
    m = Thaum::MultiSelect.new(items: %w[a])
    emitted = capture_emits(m)
    event = key(:f1)
    m.on_key(event)
    assert_equal [event], emitted
  end

  # --- Toggling ---

  def test_space_toggles_the_cursor_item_and_emits_the_checked_set
    m = Thaum::MultiSelect.new(items: %w[apple banana cherry], checked: [2], cursor: 0)
    emitted = capture_emits(m)
    m.on_key(key(" "))
    assert_equal [0, 2], m.checked
    assert_instance_of Thaum::MultiSelect::ChangedEvent, emitted.last
    assert_equal [0, 2], emitted.last.indices
    assert_equal %w[apple cherry], emitted.last.items
    m.on_key(key(" "))
    assert_equal [2], m.checked
    assert_equal [2], emitted.last.indices
    assert_equal 2, emitted.size
  end

  def test_the_cursor_stays_put_when_toggling
    m = Thaum::MultiSelect.new(items: %w[a b c], cursor: 1)
    m.on_key(key(" "))
    assert_equal 1, m.cursor
  end

  def test_enter_also_toggles
    m = Thaum::MultiSelect.new(items: %w[a b c], cursor: 1)
    m.on_key(key(:enter))
    assert_equal [1], m.checked
  end

  def test_modified_space_and_enter_do_not_toggle
    [{ ctrl: true }, { alt: true }].each do |mods|
      [" ", :enter].each do |name|
        m = Thaum::MultiSelect.new(items: %w[a b])
        emitted = capture_emits(m)
        event = key(name, **mods)
        m.on_key(event)
        assert_equal [], m.checked, "#{mods} #{name.inspect} should not toggle"
        assert_equal [event], emitted
      end
    end
  end

  def test_toggling_in_an_empty_list_does_nothing
    m = Thaum::MultiSelect.new(items: [])
    emitted = capture_emits(m)
    m.on_key(key(" "))
    assert_equal [], m.checked
    assert_empty emitted
  end

  # --- Select all / none ---

  def test_ctrl_a_checks_every_item
    m = Thaum::MultiSelect.new(items: %w[a b c], checked: [1])
    emitted = capture_emits(m)
    m.on_key(key("a", ctrl: true))
    assert_equal [0, 1, 2], m.checked
    assert_equal 1, emitted.size
    assert_equal %w[a b c], emitted.first.items
  end

  def test_ctrl_a_with_every_item_checked_clears_them
    m = Thaum::MultiSelect.new(items: %w[a b c], checked: [0, 1, 2])
    emitted = capture_emits(m)
    m.on_key(key("a", ctrl: true))
    assert_equal [], m.checked
    assert_equal [[]], emitted.map(&:indices)
  end

  def test_ctrl_a_on_an_empty_list_emits_nothing
    m = Thaum::MultiSelect.new(items: [])
    emitted = capture_emits(m)
    m.on_key(key("a", ctrl: true))
    assert_empty emitted
  end

  def test_plain_a_is_not_select_all
    m = Thaum::MultiSelect.new(items: %w[a b])
    emitted = capture_emits(m)
    event = key("a")
    m.on_key(event)
    assert_equal [], m.checked
    assert_equal [event], emitted
  end

  # --- Changing the items ---

  def test_items_writer_keeps_the_cursor_index_clamped
    m = Thaum::MultiSelect.new(items: (1..8).map(&:to_s), cursor: 7)
    m.items = %w[x y]
    assert_equal %w[x y], m.items
    assert_equal 1, m.cursor
    m.items = %w[d e f g]
    assert_equal 1, m.cursor
  end

  def test_items_writer_carries_checks_to_equal_items
    m = Thaum::MultiSelect.new(items: %w[a b c d], checked: [1, 3])
    m.items = %w[d x b]
    assert_equal [0, 2], m.checked
    assert_equal %w[d b], m.value
  end

  def test_items_writer_checks_as_many_duplicates_as_were_checked
    m = Thaum::MultiSelect.new(items: %w[a a b], checked: [0])
    m.items = %w[b a a]
    assert_equal [1], m.checked
  end

  # == is the documented match, not eql?/hash: 1 == 1.0, and an item with
  # only a value-based == still carries its check.
  def test_items_writer_matches_checked_items_by_double_equals
    m = Thaum::MultiSelect.new(items: [1, 2, 3], checked: [0, 2])
    m.items = [3.0, 1.0, 2]
    assert_equal [0, 1], m.checked
  end

  def test_items_writer_requests_redraw
    m = Thaum::MultiSelect.new(items: %w[a b c])
    redraws = 0
    m.define_singleton_method(:request_redraw) { redraws += 1 }
    m.items = %w[d]
    assert_equal 1, redraws
  end

  def test_items_writer_to_empty_does_not_raise
    m = Thaum::MultiSelect.new(items: %w[a b c], checked: [2], cursor: 2)
    m.items = []
    assert_equal 0, m.cursor
    assert_equal [], m.checked
    emitted = capture_emits(m)
    m.on_key(key(" "))
    m.on_key(key("a", ctrl: true))
    assert_empty emitted
  end

  def test_in_place_shrink_clamps_the_cursor_for_toggling
    m = Thaum::MultiSelect.new(items: (1..8).map(&:to_s), cursor: 7)
    m.items.replace(%w[x y])
    emitted = capture_emits(m)
    m.on_key(key(" "))
    assert_equal [1], m.checked
    assert_equal [%w[y]], emitted.map(&:items)
  end

  def test_in_place_shrink_drops_checks_past_the_end
    m = Thaum::MultiSelect.new(items: (1..8).map(&:to_s), checked: [0, 6])
    m.items.replace(%w[x y])
    assert_equal [0], m.checked
    assert_equal %w[x], m.value
    refute m.checked?(6)
  end

  def test_in_place_shrink_then_select_all_checks_only_what_is_there
    m = Thaum::MultiSelect.new(items: (1..8).map(&:to_s), checked: [6])
    m.items.replace(%w[x y])
    emitted = capture_emits(m)
    m.on_key(key("a", ctrl: true))
    assert_equal [0, 1], m.checked
    assert_equal [[0, 1]], emitted.map(&:indices)
  end

  def test_checks_dropped_by_a_key_stay_dropped_when_items_grow_back
    m = Thaum::MultiSelect.new(items: (1..8).map(&:to_s), checked: [6])
    m.items.replace(%w[x y])
    m.on_key(key(:down))
    m.items.replace((1..8).map(&:to_s))
    assert_equal [], m.checked
  end

  # A frame is not input: whether one fell between the shrink and the
  # regrowth must not change the cursor or the checks.
  def test_shrink_and_regrowth_leave_the_same_cursor_and_checks_with_or_without_a_frame
    results = [false, true].map do |frame_between|
      m = Thaum::MultiSelect.new(items: ("a".."j").to_a, checked: [0, 9], cursor: 9)
      m.items.slice!(3..)
      m.render(canvas: canvas, theme: theme) if frame_between
      m.items.concat(("d".."j").to_a)
      [m.cursor, m.checked]
    end
    assert_equal [[9, [0, 9]], [9, [0, 9]]], results
  end

  def test_a_key_on_a_shrunk_list_keeps_the_cursor_when_items_grow_back
    m = Thaum::MultiSelect.new(items: ("a".."j").to_a, cursor: 9)
    m.items.slice!(3..)
    m.on_key(key("q"))
    m.items.concat(("d".."j").to_a)
    assert_equal 2, m.cursor
  end

  # --- Rendering ---

  def test_renders_a_check_mark_and_label_per_item
    m = Thaum::MultiSelect.new(items: %w[ham eggs toast], checked: [0, 2])
    m.render(canvas: canvas, theme: theme)
    assert_snapshot(actual: buffer.to_text_snapshot, name: "multi_select/checked")
  end

  def test_cursor_row_gets_the_selection_colors_and_highlight
    m = Thaum::MultiSelect.new(items: %w[a b c], cursor: 1)
    m.render(canvas: canvas, theme: theme)
    assert_equal theme.selection, buffer.cell(x: 0, y: 1).style.bg
    assert buffer.cell(x: 0, y: 1).style.highlight
    assert_equal theme.selection, buffer.cell(x: 13, y: 1).style.bg, "the whole row is filled"
    refute_equal theme.selection, buffer.cell(x: 0, y: 0).style.bg
    refute buffer.cell(x: 0, y: 0).style.highlight
  end

  def test_checked_mark_takes_the_accent_color_off_the_cursor_row
    m = Thaum::MultiSelect.new(items: %w[a b], checked: [1])
    m.render(canvas: canvas, theme: theme)
    assert_equal theme.accent, buffer.cell(x: 1, y: 1).style.fg
    assert_equal theme.fg, buffer.cell(x: 4, y: 1).style.fg
  end

  def test_truecolor_snapshot
    m = Thaum::MultiSelect.new(items: %w[ham eggs toast], checked: [0, 2], cursor: 1)
    m.render(canvas: canvas, theme: theme)
    assert_snapshot(actual: buffer.to_ansi_snapshot, name: "multi_select/truecolor")
  end

  def test_sixteen_colors_show_the_cursor_in_reverse_video
    m = Thaum::MultiSelect.new(items: %w[ham eggs toast], checked: [0, 2], cursor: 1)
    m.render(canvas: canvas, theme: theme)
    out = terminal_output(:ansi)
    refute_includes out, "38;2;"
    assert_match(/\e\[7m(\e\[[\d;]*m)*\[ \] eggs/, out)
    assert_snapshot(actual: out, name: "multi_select/ansi16")
  end

  def test_no_color_keeps_the_checks_in_the_marks_and_the_cursor_in_reverse_video
    m = Thaum::MultiSelect.new(items: %w[ham eggs toast], checked: [0, 2], cursor: 1)
    m.render(canvas: canvas, theme: theme)
    out = terminal_output(:none)
    refute_match(/\e\[[34]\d/, out, "no color codes")
    assert_match(/\e\[7m(\e\[[\d;]*m)*\[ \] eggs/, out)
    assert_match(/\[X\](\e\[[\d;]*m)* ham/, out)
    assert_match(/\[X\](\e\[[\d;]*m)* toast/, out)
    assert_snapshot(actual: out, name: "multi_select/no_color")
  end

  def test_scrolls_to_keep_the_cursor_in_view
    m = Thaum::MultiSelect.new(items: (0..9).map(&:to_s), cursor: 7)
    m.render(canvas: canvas, theme: theme)
    assert_equal "[ ] 4", buffer.row_text(y: 0).strip
    assert_equal "[ ] 7", buffer.row_text(y: 3).strip
  end

  def test_in_place_shrink_renders_the_items_that_remain
    m = Thaum::MultiSelect.new(items: (0..9).map(&:to_s), checked: [8], cursor: 9)
    m.items.replace(%w[x y])
    m.render(canvas: canvas, theme: theme)
    assert_equal "[ ] x", buffer.row_text(y: 0).strip
    assert_equal "[ ] y", buffer.row_text(y: 1).strip
    assert_equal theme.selection, buffer.cell(x: 0, y: 1).style.bg
    m.on_key(key("q"))
    m.items.replace((0..9).map(&:to_s))
    assert_equal [], m.checked, "checks dropped by a key stay dropped"
    assert_equal 1, m.cursor
  end

  def test_renders_an_empty_list_as_blank
    Thaum::MultiSelect.new(items: []).render(canvas: canvas, theme: theme)
    assert_equal "", buffer.row_text(y: 0).strip
  end

  # --- Mouse ---

  def mouse(x:, y:, action: :press, button: :left)
    Thaum::MouseEvent.new(button: button, action: action, abs_x: x, abs_y: y)
  end

  def test_left_press_on_a_row_moves_the_cursor_and_toggles_it
    m = Thaum::MultiSelect.new(items: %w[a b c])
    m.render(canvas: canvas, theme: theme)
    emitted = capture_emits(m)
    m.on_mouse(mouse(x: 6, y: 2))
    assert_equal 2, m.cursor
    assert_equal [2], m.checked
    m.on_mouse(mouse(x: 0, y: 2))
    assert_equal [], m.checked
    assert_equal [[2], []], emitted.map(&:indices)
  end

  def test_press_counts_rows_from_the_scrolled_offset
    m = Thaum::MultiSelect.new(items: (0..9).map(&:to_s), cursor: 7) # rows 4..7 visible
    m.render(canvas: canvas, theme: theme)
    m.on_mouse(mouse(x: 0, y: 1))
    assert_equal [5], m.checked
  end

  def test_press_below_the_last_item_is_ignored
    m = Thaum::MultiSelect.new(items: %w[a b])
    m.render(canvas: canvas, theme: theme)
    emitted = capture_emits(m)
    m.on_mouse(mouse(x: 0, y: 3))
    assert_equal [], m.checked
    assert_equal 0, m.cursor
    assert_empty emitted
  end

  def test_release_drag_and_other_buttons_do_not_toggle
    m = Thaum::MultiSelect.new(items: %w[a b c])
    m.render(canvas: canvas, theme: theme)
    emitted = capture_emits(m)
    events = [mouse(x: 0, y: 1, action: :release), mouse(x: 0, y: 1, action: :drag),
              mouse(x: 0, y: 1, button: :right), mouse(x: 0, y: 1, action: :scroll, button: :wheel_down)]
    events.each { m.on_mouse(_1) }
    assert_equal [], m.checked
    assert_equal events, emitted, "unhandled mouse events bubble"
  end

  # --- Scroll position ---

  def rows_shown = (0...4).map { buffer.row_text(y: _1).strip[4..] }

  def test_a_click_does_not_move_the_view
    s = Thaum::MultiSelect.new(items: (0..9).map(&:to_s), cursor: 9) # rows 6..9 visible
    s.render(canvas: canvas, theme: theme)
    s.on_mouse(mouse(x: 0, y: 0))
    s.render(canvas: canvas, theme: theme)
    assert_equal 6, s.cursor
    assert_equal %w[6 7 8 9], rows_shown
  end

  def test_moving_up_inside_the_view_does_not_scroll
    s = Thaum::MultiSelect.new(items: (0..9).map(&:to_s), cursor: 9)
    s.render(canvas: canvas, theme: theme)
    2.times { s.on_key(key(:up)) }
    s.render(canvas: canvas, theme: theme)
    assert_equal %w[6 7 8 9], rows_shown
  end

  def test_moving_above_the_view_scrolls_it_up_to_the_cursor
    s = Thaum::MultiSelect.new(items: (0..9).map(&:to_s), cursor: 9)
    s.render(canvas: canvas, theme: theme)
    4.times { s.on_key(key(:up)) }
    s.render(canvas: canvas, theme: theme)
    assert_equal %w[5 6 7 8], rows_shown
  end

  def test_a_shrunk_list_pulls_the_view_back_to_fill_the_rect
    s = Thaum::MultiSelect.new(items: (0..9).map(&:to_s), cursor: 9)
    s.render(canvas: canvas, theme: theme)
    s.items = (0..4).map(&:to_s)
    s.render(canvas: canvas, theme: theme)
    assert_equal %w[1 2 3 4], rows_shown
  end
end
