# frozen_string_literal: true

require "test_helper"
require "stringio"
require "thaum/minitest"

class TestRadioGroup < Minitest::Test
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

  def test_starts_with_nothing_chosen_and_cursor_on_first_item
    r = Thaum::RadioGroup.new(items: %w[a b c])
    assert_equal %w[a b c], r.items
    assert_nil r.chosen
    assert_nil r.value
    assert_equal 0, r.cursor
  end

  def test_initial_choice_puts_the_cursor_on_it
    r = Thaum::RadioGroup.new(items: %w[a b c], chosen: 2)
    assert_equal 2, r.chosen
    assert_equal "c", r.value
    assert_equal 2, r.cursor
  end

  def test_initial_cursor_can_differ_from_the_choice
    r = Thaum::RadioGroup.new(items: %w[a b c], chosen: 2, cursor: 0)
    assert_equal 0, r.cursor
    assert_equal 2, r.chosen
  end

  def test_out_of_range_cursor_is_clamped
    assert_equal 2, Thaum::RadioGroup.new(items: %w[a b c], cursor: 9).cursor
    assert_equal 0, Thaum::RadioGroup.new(items: %w[a b c], cursor: -1).cursor
    assert_equal 0, Thaum::RadioGroup.new(items: [], cursor: 3).cursor
  end

  def test_out_of_range_choice_raises
    assert_raises(ArgumentError) { Thaum::RadioGroup.new(items: %w[a b c], chosen: 3) }
    assert_raises(ArgumentError) { Thaum::RadioGroup.new(items: %w[a b c], chosen: -1) }
    assert_raises(ArgumentError) { Thaum::RadioGroup.new(items: [], chosen: 0) }
  end

  # --- Navigation ---

  def test_down_and_up_move_the_cursor_within_the_items
    r = Thaum::RadioGroup.new(items: %w[a b c])
    r.on_key(key(:down))
    assert_equal 1, r.cursor
    3.times { r.on_key(key(:down)) }
    assert_equal 2, r.cursor
    r.on_key(key(:up))
    assert_equal 1, r.cursor
    3.times { r.on_key(key(:up)) }
    assert_equal 0, r.cursor
  end

  def test_up_at_the_first_item_is_passed_on
    r = Thaum::RadioGroup.new(items: %w[a b c])
    emitted = capture_emits(r)
    up = key(:up)
    r.on_key(up)
    assert_equal [up], emitted
    assert_same up, emitted.first
    assert_equal 0, r.cursor
  end

  def test_down_at_the_last_item_is_passed_on
    r = Thaum::RadioGroup.new(items: %w[a b c], cursor: 2)
    emitted = capture_emits(r)
    down = key(:down)
    r.on_key(down)
    assert_same down, emitted.first
    assert_equal 1, emitted.size
    assert_equal 2, r.cursor
  end

  def test_an_arrow_that_can_move_is_not_passed_on
    r = Thaum::RadioGroup.new(items: %w[a b c], cursor: 1)
    emitted = capture_emits(r)
    r.on_key(key(:down))
    r.on_key(key(:up))
    r.on_key(key(:up))
    assert_empty emitted
    assert_equal 0, r.cursor
  end

  def test_arrows_on_an_empty_list_are_passed_on
    r = Thaum::RadioGroup.new(items: [])
    emitted = capture_emits(r)
    r.on_key(key(:up))
    r.on_key(key(:down))
    assert_equal %i[up down], emitted.map(&:key)
  end

  def test_page_down_at_the_end_still_clamps
    r = Thaum::RadioGroup.new(items: %w[a b c], cursor: 2)
    emitted = capture_emits(r)
    r.on_key(key(:page_down))
    r.on_key(key(:end))
    assert_empty emitted
    assert_equal 2, r.cursor
  end

  def test_shift_arrow_at_an_edge_still_clamps
    r = Thaum::RadioGroup.new(items: %w[a b c])
    emitted = capture_emits(r)
    r.on_key(key(:up, shift: true))
    assert_empty emitted
    assert_equal 0, r.cursor
  end

  def test_home_end_and_page_keys_move_the_cursor
    r = Thaum::RadioGroup.new(items: (0..24).map(&:to_s))
    r.on_key(key(:end))
    assert_equal 24, r.cursor
    r.on_key(key(:page_up))
    assert_equal 14, r.cursor
    r.on_key(key(:home))
    assert_equal 0, r.cursor
    r.on_key(key(:page_down))
    assert_equal 10, r.cursor
    3.times { r.on_key(key(:page_down)) }
    assert_equal 24, r.cursor
  end

  def test_moving_does_not_choose
    r = Thaum::RadioGroup.new(items: %w[a b c])
    emitted = capture_emits(r)
    r.on_key(key(:down))
    assert_nil r.chosen
    assert_empty emitted
  end

  def test_navigation_in_an_empty_group_does_not_raise
    r = Thaum::RadioGroup.new(items: [])
    %i[down up home end page_up page_down].each { r.on_key(key(_1)) }
    assert_equal 0, r.cursor
  end

  def test_unhandled_key_propagates
    r = Thaum::RadioGroup.new(items: %w[a])
    emitted = capture_emits(r)
    event = key(:f1)
    r.on_key(event)
    assert_equal [event], emitted
  end

  # --- Choosing ---

  def test_space_chooses_the_cursor_item_and_emits_changed
    r = Thaum::RadioGroup.new(items: %w[apple banana cherry], cursor: 1)
    emitted = capture_emits(r)
    r.on_key(key(" "))
    assert_equal 1, r.chosen
    assert_equal "banana", r.value
    assert_equal 1, emitted.size
    assert_instance_of Thaum::RadioGroup::ChangedEvent, emitted.first
    assert_equal 1, emitted.first.index
    assert_equal "banana", emitted.first.item
  end

  def test_enter_also_chooses
    r = Thaum::RadioGroup.new(items: %w[a b c], cursor: 2)
    r.on_key(key(:enter))
    assert_equal 2, r.chosen
  end

  def test_choosing_another_item_replaces_the_choice
    r = Thaum::RadioGroup.new(items: %w[a b c], chosen: 0, cursor: 2)
    emitted = capture_emits(r)
    r.on_key(key(" "))
    assert_equal 2, r.chosen
    assert_equal [2], emitted.map(&:index)
  end

  def test_choosing_the_chosen_item_again_emits_nothing
    r = Thaum::RadioGroup.new(items: %w[a b c], chosen: 1)
    emitted = capture_emits(r)
    r.on_key(key(" "))
    r.on_key(key(:enter))
    assert_equal 1, r.chosen
    assert_empty emitted
  end

  def test_modified_space_and_enter_do_not_choose
    [{ ctrl: true }, { alt: true }].each do |mods|
      [" ", :enter].each do |name|
        r = Thaum::RadioGroup.new(items: %w[a b])
        emitted = capture_emits(r)
        event = key(name, **mods)
        r.on_key(event)
        assert_nil r.chosen, "#{mods} #{name.inspect} should not choose"
        assert_equal [event], emitted
      end
    end
  end

  def test_choosing_in_an_empty_group_does_nothing
    r = Thaum::RadioGroup.new(items: [])
    emitted = capture_emits(r)
    r.on_key(key(" "))
    assert_nil r.chosen
    assert_empty emitted
  end

  def test_chosen_writer_sets_the_choice_without_emitting
    r = Thaum::RadioGroup.new(items: %w[a b c])
    emitted = capture_emits(r)
    redraws = 0
    r.define_singleton_method(:request_redraw) { redraws += 1 }
    r.chosen = 2
    assert_equal 2, r.chosen
    assert_equal 1, redraws
    r.chosen = nil
    assert_nil r.chosen
    assert_empty emitted
    assert_raises(ArgumentError) { r.chosen = 3 }
  end

  # --- Changing the items ---

  def test_items_writer_keeps_the_cursor_index_clamped
    r = Thaum::RadioGroup.new(items: (1..8).map(&:to_s), cursor: 7)
    r.items = %w[x y]
    assert_equal %w[x y], r.items
    assert_equal 1, r.cursor
    r.items = %w[d e f g]
    assert_equal 1, r.cursor
  end

  def test_items_writer_follows_the_chosen_item
    r = Thaum::RadioGroup.new(items: %w[a b c], chosen: 1)
    r.items = %w[z b]
    assert_equal 1, r.chosen
    r.items = %w[b z]
    assert_equal 0, r.chosen
    assert_equal "b", r.value
  end

  def test_items_writer_clears_a_choice_the_new_items_lack
    r = Thaum::RadioGroup.new(items: %w[a b c], chosen: 1)
    r.items = %w[x y z]
    assert_nil r.chosen
  end

  def test_items_writer_follows_a_chosen_nil_item
    r = Thaum::RadioGroup.new(items: [nil, "x"], chosen: 0)
    r.items = ["x", nil]
    assert_equal 1, r.chosen
  end

  def test_items_writer_requests_redraw
    r = Thaum::RadioGroup.new(items: %w[a b c])
    redraws = 0
    r.define_singleton_method(:request_redraw) { redraws += 1 }
    r.items = %w[d]
    assert_equal 1, redraws
  end

  def test_items_writer_to_empty_does_not_raise
    r = Thaum::RadioGroup.new(items: %w[a b c], chosen: 2, cursor: 2)
    r.items = []
    assert_equal 0, r.cursor
    assert_nil r.chosen
    emitted = capture_emits(r)
    r.on_key(key(" "))
    assert_empty emitted
  end

  def test_in_place_shrink_clamps_the_cursor_for_choosing
    r = Thaum::RadioGroup.new(items: (1..8).map(&:to_s), cursor: 7)
    r.items.replace(%w[x y])
    emitted = capture_emits(r)
    r.on_key(key(" "))
    assert_equal 1, emitted.first.index
    assert_equal "y", emitted.first.item
  end

  def test_in_place_shrink_drops_a_choice_past_the_end
    r = Thaum::RadioGroup.new(items: (1..8).map(&:to_s), chosen: 6)
    r.items.replace(%w[x y])
    assert_nil r.chosen
    assert_nil r.value
  end

  def test_in_place_shrink_to_empty_does_not_emit
    r = Thaum::RadioGroup.new(items: %w[a b c], cursor: 2)
    r.items.clear
    emitted = capture_emits(r)
    r.on_key(key(:enter))
    assert_empty emitted
  end

  def test_a_choice_dropped_by_a_key_stays_dropped_when_items_grow_back
    r = Thaum::RadioGroup.new(items: (1..8).map(&:to_s), chosen: 6, cursor: 0)
    r.items.replace(%w[x y])
    r.on_key(key(:down))
    r.items.replace((1..8).map(&:to_s))
    assert_nil r.chosen
  end

  # A frame is not input: whether one fell between the shrink and the
  # regrowth must not change the cursor or the choice.
  def test_shrink_and_regrowth_leave_the_same_cursor_and_choice_with_or_without_a_frame
    results = [false, true].map do |frame_between|
      r = Thaum::RadioGroup.new(items: ("a".."j").to_a, chosen: 9, cursor: 9)
      r.items.slice!(3..)
      r.render(canvas: canvas, theme: theme) if frame_between
      r.items.concat(("d".."j").to_a)
      [r.cursor, r.chosen]
    end
    assert_equal [[9, 9], [9, 9]], results
  end

  def test_a_key_on_a_shrunk_group_keeps_the_cursor_when_items_grow_back
    r = Thaum::RadioGroup.new(items: ("a".."j").to_a, cursor: 9)
    r.items.slice!(3..)
    r.on_key(key("q"))
    r.items.concat(("d".."j").to_a)
    assert_equal 2, r.cursor
  end

  # --- Rendering ---

  def test_renders_a_radio_mark_and_label_per_item
    r = Thaum::RadioGroup.new(items: %w[small medium large], chosen: 1)
    r.render(canvas: canvas, theme: theme)
    assert_snapshot(actual: buffer.to_text_snapshot, name: "radio_group/chosen")
  end

  def test_cursor_row_gets_the_selection_colors_and_highlight
    r = Thaum::RadioGroup.new(items: %w[a b c], cursor: 1)
    r.render(canvas: canvas, theme: theme)
    cursor_cell = buffer.cell(x: 0, y: 1)
    assert_equal theme.selection, cursor_cell.style.bg
    assert cursor_cell.style.highlight
    assert_equal theme.selection, buffer.cell(x: 13, y: 1).style.bg, "the whole row is filled"
    refute_equal theme.selection, buffer.cell(x: 0, y: 0).style.bg
    refute buffer.cell(x: 0, y: 0).style.highlight
  end

  def test_chosen_mark_takes_the_accent_color_off_the_cursor_row
    r = Thaum::RadioGroup.new(items: %w[a b], chosen: 1, cursor: 0)
    r.render(canvas: canvas, theme: theme)
    assert_equal theme.accent, buffer.cell(x: 1, y: 1).style.fg
    assert_equal theme.fg, buffer.cell(x: 4, y: 1).style.fg
  end

  def test_truecolor_snapshot
    r = Thaum::RadioGroup.new(items: %w[small medium large], chosen: 2, cursor: 1)
    r.render(canvas: canvas, theme: theme)
    assert_snapshot(actual: buffer.to_ansi_snapshot, name: "radio_group/truecolor")
  end

  def test_sixteen_colors_show_the_cursor_in_reverse_video
    r = Thaum::RadioGroup.new(items: %w[small medium large], chosen: 2, cursor: 1)
    r.render(canvas: canvas, theme: theme)
    out = terminal_output(:ansi)
    refute_includes out, "38;2;"
    assert_match(/\e\[7m(\e\[[\d;]*m)*\( \) medium/, out)
    assert_includes out, "(•)"
    assert_snapshot(actual: out, name: "radio_group/ansi16")
  end

  def test_no_color_keeps_the_choice_in_the_mark_and_the_cursor_in_reverse_video
    r = Thaum::RadioGroup.new(items: %w[small medium large], chosen: 2, cursor: 1)
    r.render(canvas: canvas, theme: theme)
    out = terminal_output(:none)
    refute_match(/\e\[[34]\d/, out, "no color codes")
    assert_match(/\e\[7m(\e\[[\d;]*m)*\( \) medium/, out)
    assert_match(/\(•\)(\e\[[\d;]*m)* large/, out)
    assert_snapshot(actual: out, name: "radio_group/no_color")
  end

  def test_scrolls_to_keep_the_cursor_in_view
    r = Thaum::RadioGroup.new(items: (0..9).map(&:to_s), cursor: 7)
    r.render(canvas: canvas, theme: theme)
    assert_equal "( ) 4", buffer.row_text(y: 0).strip
    assert_equal "( ) 7", buffer.row_text(y: 3).strip
  end

  def test_in_place_shrink_renders_the_items_that_remain
    r = Thaum::RadioGroup.new(items: (0..9).map(&:to_s), chosen: 8, cursor: 9)
    r.items.replace(%w[x y])
    r.render(canvas: canvas, theme: theme)
    assert_equal "( ) x", buffer.row_text(y: 0).strip
    assert_equal "( ) y", buffer.row_text(y: 1).strip
    assert_equal theme.selection, buffer.cell(x: 0, y: 1).style.bg
    r.on_key(key("q"))
    r.items.replace((0..9).map(&:to_s))
    assert_nil r.chosen, "a choice dropped by a key stays dropped"
    assert_equal 1, r.cursor
  end

  def test_renders_an_empty_group_as_blank
    Thaum::RadioGroup.new(items: []).render(canvas: canvas, theme: theme)
    assert_equal "", buffer.row_text(y: 0).strip
  end

  # --- Mouse ---

  def mouse(x:, y:, action: :press, button: :left)
    Thaum::MouseEvent.new(button: button, action: action, abs_x: x, abs_y: y)
  end

  def test_left_press_on_a_row_moves_the_cursor_and_chooses_it
    r = Thaum::RadioGroup.new(items: %w[a b c])
    r.render(canvas: canvas, theme: theme)
    emitted = capture_emits(r)
    r.on_mouse(mouse(x: 6, y: 2))
    assert_equal 2, r.cursor
    assert_equal 2, r.chosen
    assert_equal([[2, "c"]], emitted.map { [_1.index, _1.item] })
  end

  def test_press_counts_rows_from_the_scrolled_offset
    r = Thaum::RadioGroup.new(items: (0..9).map(&:to_s), cursor: 7) # rows 4..7 visible
    r.render(canvas: canvas, theme: theme)
    r.on_mouse(mouse(x: 0, y: 1))
    assert_equal 5, r.chosen
  end

  def test_press_below_the_last_item_is_ignored
    r = Thaum::RadioGroup.new(items: %w[a b])
    r.render(canvas: canvas, theme: theme)
    emitted = capture_emits(r)
    r.on_mouse(mouse(x: 0, y: 3))
    assert_nil r.chosen
    assert_equal 0, r.cursor
    assert_empty emitted
  end

  def test_release_drag_and_other_buttons_do_not_choose
    r = Thaum::RadioGroup.new(items: %w[a b c])
    r.render(canvas: canvas, theme: theme)
    emitted = capture_emits(r)
    events = [mouse(x: 0, y: 1, action: :release), mouse(x: 0, y: 1, action: :drag),
              mouse(x: 0, y: 1, button: :right), mouse(x: 0, y: 1, action: :scroll, button: :wheel_down)]
    events.each { r.on_mouse(_1) }
    assert_nil r.chosen
    assert_equal events, emitted, "unhandled mouse events bubble"
  end

  # --- Scroll position ---

  def rows_shown = (0...4).map { buffer.row_text(y: _1).strip[4..] }

  def test_a_click_does_not_move_the_view
    s = Thaum::RadioGroup.new(items: (0..9).map(&:to_s), cursor: 9) # rows 6..9 visible
    s.render(canvas: canvas, theme: theme)
    s.on_mouse(mouse(x: 0, y: 0))
    s.render(canvas: canvas, theme: theme)
    assert_equal 6, s.cursor
    assert_equal %w[6 7 8 9], rows_shown
  end

  def test_moving_up_inside_the_view_does_not_scroll
    s = Thaum::RadioGroup.new(items: (0..9).map(&:to_s), cursor: 9)
    s.render(canvas: canvas, theme: theme)
    2.times { s.on_key(key(:up)) }
    s.render(canvas: canvas, theme: theme)
    assert_equal %w[6 7 8 9], rows_shown
  end

  def test_moving_above_the_view_scrolls_it_up_to_the_cursor
    s = Thaum::RadioGroup.new(items: (0..9).map(&:to_s), cursor: 9)
    s.render(canvas: canvas, theme: theme)
    4.times { s.on_key(key(:up)) }
    s.render(canvas: canvas, theme: theme)
    assert_equal %w[5 6 7 8], rows_shown
  end

  def test_a_shrunk_list_pulls_the_view_back_to_fill_the_rect
    s = Thaum::RadioGroup.new(items: (0..9).map(&:to_s), cursor: 9)
    s.render(canvas: canvas, theme: theme)
    s.items = (0..4).map(&:to_s)
    s.render(canvas: canvas, theme: theme)
    assert_equal %w[1 2 3 4], rows_shown
  end

  def test_content_size_is_the_widest_item_and_a_row_per_item
    group = Thaum::RadioGroup.new(items: %w[S medium 日本])

    assert_equal({ width: 10, height: 3 }, group.content_size(width: 80, height: 24))
  end

  def test_content_size_ignores_the_choice_and_follows_the_items
    group = Thaum::RadioGroup.new(items: %w[a bb], chosen: 1)
    group.items = %w[ccc]

    assert_equal({ width: 7, height: 1 }, group.content_size(width: 80, height: 24))
    group.items = []

    assert_equal({ width: 0, height: 0 }, group.content_size(width: 80, height: 24))
  end
end
