# frozen_string_literal: true

require "test_helper"

class TestSelect < Minitest::Test
  def buffer = @buffer ||= Thaum::Rendering::Buffer.new(width: 20, height: 5)

  def canvas
    @canvas ||= Thaum::Rendering::Canvas.new(buffer: buffer,
                                             rect: Thaum::Rect.new(x: 0, y: 0, width: 20, height: 5))
  end

  def theme = @theme ||= Thaum::Themes[:catppuccin_mocha]

  # --- State ---

  def test_default_cursor_is_zero
    s = Thaum::Select.new(items: %w[a b c])
    assert_equal 0, s.cursor
    assert_equal %w[a b c], s.items
  end

  def test_initial_cursor_can_be_set
    s = Thaum::Select.new(items: %w[a b c], cursor: 2)
    assert_equal 2, s.cursor
  end

  def test_empty_items_is_allowed
    s = Thaum::Select.new(items: [])
    assert_equal 0, s.cursor
    assert_nil s.current
  end

  # --- Navigation ---

  def test_down_advances_cursor
    s = Thaum::Select.new(items: %w[a b c])
    s.on_key(Thaum::KeyEvent.new(key: :down))
    assert_equal 1, s.cursor
  end

  def test_down_clamps_at_end
    s = Thaum::Select.new(items: %w[a b c], cursor: 2)
    s.on_key(Thaum::KeyEvent.new(key: :down))
    assert_equal 2, s.cursor
  end

  def test_up_retreats_cursor
    s = Thaum::Select.new(items: %w[a b c], cursor: 2)
    s.on_key(Thaum::KeyEvent.new(key: :up))
    assert_equal 1, s.cursor
  end

  def test_up_clamps_at_zero
    s = Thaum::Select.new(items: %w[a b c])
    s.on_key(Thaum::KeyEvent.new(key: :up))
    assert_equal 0, s.cursor
  end

  def test_up_at_the_first_item_is_passed_on
    s = Thaum::Select.new(items: %w[a b c])
    emitted = capture_emits(s)
    up = Thaum::KeyEvent.new(key: :up)
    s.on_key(up)
    assert_equal 1, emitted.size
    assert_same up, emitted.first
    assert_equal 0, s.cursor
  end

  def test_down_at_the_last_item_is_passed_on
    s = Thaum::Select.new(items: %w[a b c], cursor: 2)
    emitted = capture_emits(s)
    down = Thaum::KeyEvent.new(key: :down)
    s.on_key(down)
    assert_equal 1, emitted.size
    assert_same down, emitted.first
    assert_equal 2, s.cursor
  end

  def test_an_arrow_that_can_move_is_not_passed_on
    s = Thaum::Select.new(items: %w[a b c], cursor: 1)
    emitted = capture_emits(s)
    s.on_key(Thaum::KeyEvent.new(key: :down))
    s.on_key(Thaum::KeyEvent.new(key: :up))
    assert_empty emitted
  end

  def test_arrows_with_no_items_are_passed_on
    s = Thaum::Select.new(items: [])
    emitted = capture_emits(s)
    s.on_key(Thaum::KeyEvent.new(key: :up))
    s.on_key(Thaum::KeyEvent.new(key: :down))
    assert_equal %i[up down], emitted.map(&:key)
  end

  def test_a_modified_arrow_at_an_edge_still_clamps
    s = Thaum::Select.new(items: %w[a b c])
    emitted = capture_emits(s)
    s.on_key(Thaum::KeyEvent.new(key: :up, shift: true))
    assert_empty emitted
    assert_equal 0, s.cursor
  end

  # --- Selection ---

  def test_enter_emits_selected_with_index_and_item
    s = Thaum::Select.new(items: %w[apple banana cherry], cursor: 1)
    emitted = []
    s.define_singleton_method(:emit) { |e| emitted << e }
    s.on_key(Thaum::KeyEvent.new(key: :enter))
    assert_equal 1, emitted.size
    assert_instance_of Thaum::Select::SelectedEvent, emitted.first
    assert_equal 1, emitted.first.index
    assert_equal "banana", emitted.first.item
  end

  def test_enter_with_empty_items_does_not_emit_selected
    s = Thaum::Select.new(items: [])
    emitted = []
    s.define_singleton_method(:emit) { |e| emitted << e }
    s.on_key(Thaum::KeyEvent.new(key: :enter))
    assert_empty emitted
  end

  def test_unhandled_key_propagates
    s = Thaum::Select.new(items: %w[a])
    emitted = []
    s.define_singleton_method(:emit) { |e| emitted << e }
    evt = Thaum::KeyEvent.new(key: :f1)
    s.on_key(evt)
    assert_equal [evt], emitted
  end

  # --- Rendering ---

  def test_renders_items_each_on_own_row
    s = Thaum::Select.new(items: %w[one two three])
    s.render(canvas: canvas, theme: theme)
    assert_equal "one",   buffer.row_text(y: 0).strip
    assert_equal "two",   buffer.row_text(y: 1).strip
    assert_equal "three", buffer.row_text(y: 2).strip
  end

  def test_cursor_row_gets_selection_background
    s = Thaum::Select.new(items: %w[a b c], cursor: 1)
    s.render(canvas: canvas, theme: theme)
    assert_equal theme.selection, buffer.cell(x: 0, y: 1).style.bg
    refute_equal theme.selection, buffer.cell(x: 0, y: 0).style.bg
  end

  # --- Scrolling ---

  def test_scrolls_when_cursor_below_visible_window
    # 10 items, canvas is 5 rows tall, cursor at 7 → visible should be 3..7
    s = Thaum::Select.new(items: (0..9).map(&:to_s), cursor: 7)
    s.render(canvas: canvas, theme: theme)
    assert_equal "3", buffer.row_text(y: 0).strip
    assert_equal "7", buffer.row_text(y: 4).strip
  end

  def test_does_not_scroll_when_cursor_in_view
    s = Thaum::Select.new(items: (0..9).map(&:to_s), cursor: 2)
    s.render(canvas: canvas, theme: theme)
    assert_equal "0", buffer.row_text(y: 0).strip
    assert_equal "4", buffer.row_text(y: 4).strip
  end
  # --- Shrinking items ---

  def key(name) = Thaum::KeyEvent.new(key: name)

  def capture_emits(sigil)
    emitted = []
    sigil.define_singleton_method(:emit) { |e| emitted << e }
    emitted
  end

  def test_constructor_clamps_cursor_past_end
    s = Thaum::Select.new(items: %w[a b c], cursor: 9)
    assert_equal 2, s.cursor
    assert_equal "c", s.current
  end

  def test_constructor_clamps_negative_cursor
    s = Thaum::Select.new(items: %w[a b c], cursor: -1)
    assert_equal 0, s.cursor
    assert_equal "a", s.current
  end

  def test_constructor_with_empty_items_and_cursor_does_not_raise
    s = Thaum::Select.new(items: [], cursor: 3)
    assert_equal 0, s.cursor
    assert_nil s.current
  end

  def test_items_writer_replaces_items_and_clamps_cursor
    s = Thaum::Select.new(items: (1..8).map(&:to_s), cursor: 7)
    s.items = %w[x y]
    assert_equal %w[x y], s.items
    assert_equal 1, s.cursor
    assert_equal "y", s.current
  end

  def test_items_writer_keeps_cursor_in_range
    s = Thaum::Select.new(items: %w[a b c], cursor: 1)
    s.items = %w[d e f g]
    assert_equal 1, s.cursor
  end

  def test_items_writer_to_empty_does_not_raise
    s = Thaum::Select.new(items: %w[a b c], cursor: 2)
    s.items = []
    assert_equal 0, s.cursor
    assert_nil s.current
    emitted = capture_emits(s)
    s.on_key(key(:enter))
    assert_empty emitted
    s.render(canvas: canvas, theme: theme)
  end

  def test_items_writer_requests_redraw
    s = Thaum::Select.new(items: %w[a b c])
    redraws = 0
    s.define_singleton_method(:request_redraw) { redraws += 1 }
    s.items = %w[d]
    assert_equal 1, redraws
  end

  def test_in_place_shrink_clamps_cursor_for_enter
    s = Thaum::Select.new(items: (1..8).map(&:to_s))
    7.times { s.on_key(key(:down)) }
    s.items.replace(%w[x y])
    emitted = capture_emits(s)
    s.on_key(key(:enter))
    assert_equal 1, emitted.first.index
    assert_equal "y", emitted.first.item
  end

  def test_in_place_shrink_clamps_cursor_for_navigation
    s = Thaum::Select.new(items: (1..8).map(&:to_s))
    7.times { s.on_key(key(:down)) }
    s.items.replace(%w[x y])
    s.on_key(key(:up))
    assert_equal 0, s.cursor
    assert_equal "x", s.current
  end

  def test_in_place_shrink_renders_items_and_highlights_cursor
    s = Thaum::Select.new(items: (0..9).map(&:to_s), cursor: 9)
    s.items.replace(%w[x y])
    s.render(canvas: canvas, theme: theme)
    assert_equal "x", buffer.row_text(y: 0).strip
    assert_equal "y", buffer.row_text(y: 1).strip
    assert_equal theme.selection, buffer.cell(x: 0, y: 1).style.bg
  end

  def test_in_place_shrink_to_empty_does_not_emit
    s = Thaum::Select.new(items: %w[a b c], cursor: 2)
    s.items.clear
    emitted = capture_emits(s)
    s.on_key(key(:enter))
    assert_empty emitted
    assert_nil s.current
  end

  def test_a_key_on_a_shrunk_select_keeps_the_cursor_when_items_grow_back
    s = Thaum::Select.new(items: (0..9).map(&:to_s), cursor: 9)
    s.items.replace(%w[x y])
    s.on_key(key("q"))
    s.items.replace((0..9).map(&:to_s))
    assert_equal 1, s.cursor
  end

  def test_items_writer_keeps_clamped_constructor_cursor_when_list_grows
    s = Thaum::Select.new(items: %w[a b c], cursor: 9)
    s.items = (0..9).map(&:to_s)
    assert_equal 2, s.cursor
  end

  def test_items_writer_keeps_cursor_seen_after_in_place_shrink
    s = Thaum::Select.new(items: (0..7).map(&:to_s), cursor: 7)
    s.items.replace(%w[x y])
    s.items = (0..7).map(&:to_s)
    assert_equal 1, s.cursor
  end

  def test_clamped_constructor_cursor_survives_in_place_growth
    s = Thaum::Select.new(items: %w[a b c], cursor: 9)
    s.items.push(*%w[d e f g h i j])
    assert_equal 2, s.cursor
  end

  # A frame is not input: whether one fell between the shrink and the
  # regrowth must not change which item the cursor is on.
  def test_cursor_after_shrink_and_regrowth_is_the_same_with_or_without_a_frame
    cursors = [false, true].map do |frame_between|
      s = Thaum::Select.new(items: ("a".."j").to_a, cursor: 9)
      s.items.slice!(3..)
      s.render(canvas: canvas, theme: theme) if frame_between
      s.items.concat(("d".."j").to_a)
      s.cursor
    end
    assert_equal [9, 9], cursors
  end

  def test_filtered_cursor_after_shrink_and_regrowth_is_the_same_with_or_without_a_frame
    cursors = [false, true].map do |frame_between|
      s = Thaum::Select.new(items: ("a".."j").to_a, cursor: 9, filter: true)
      s.items.slice!(3..)
      s.render(canvas: canvas, theme: theme) if frame_between
      s.items.concat(("d".."j").to_a)
      s.cursor
    end
    assert_equal [9, 9], cursors
  end

  def test_a_paste_on_a_shrunk_filtered_select_keeps_the_cursor_when_items_grow_back
    s = Thaum::Select.new(items: ("a".."j").to_a, cursor: 9, filter: true)
    s.items.slice!(3..)
    s.on_paste(Thaum::PasteEvent.new(text: "zz"))
    s.items.concat(("d".."j").to_a)
    assert_equal 2, s.cursor
  end
end
