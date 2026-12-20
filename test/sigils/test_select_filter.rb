# frozen_string_literal: true

require "test_helper"

class TestSelectFilter < Minitest::Test
  LANGUAGES = %w[Ruby Python Rust Go Crystal].freeze

  def buffer = @buffer ||= Thaum::Rendering::Buffer.new(width: 20, height: 5)

  def canvas
    @canvas ||= Thaum::Rendering::Canvas.new(buffer: buffer,
                                             rect: Thaum::Rect.new(x: 0, y: 0, width: 20, height: 5))
  end

  def theme = @theme ||= Thaum::Themes::DEFAULT

  def key(name, **) = Thaum::KeyEvent.new(key: name, **)

  def type(select, text) = text.each_char { |c| select.on_key(key(c)) }

  def capture_emits(sigil)
    emitted = []
    sigil.define_singleton_method(:emit) { |e| emitted << e }
    emitted
  end

  def filtering(items = LANGUAGES.dup, **) = Thaum::Select.new(items: items, filter: true, **)

  def rows(select)
    @buffer = nil
    @canvas = nil
    select.render(canvas: canvas, theme: theme)
    (0...buffer.height).map { |y| buffer.row_text(y: y).rstrip }
  end

  # The list rows, below the query line.
  def list(select) = rows(select).drop(1).reject(&:empty?)

  # --- opt-in ---

  def test_without_filter_typed_letters_bubble_as_before
    s = Thaum::Select.new(items: LANGUAGES.dup)
    emitted = capture_emits(s)
    s.on_key(key("q"))
    assert_equal [key("q")], emitted
    assert_nil s.query
  end

  def test_without_filter_the_first_row_is_the_first_item
    s = Thaum::Select.new(items: LANGUAGES.dup)
    assert_equal "Ruby", rows(s).first
  end

  # --- typing ---

  def test_query_starts_empty_and_shows_every_item
    s = filtering
    assert_equal "", s.query
    assert_equal LANGUAGES.first(4), list(s), "the query line takes the first row"
  end

  def test_typing_narrows_the_items
    s = filtering
    emitted = capture_emits(s)
    type(s, "ru")
    assert_equal "ru", s.query
    assert_equal %w[Ruby Rust], list(s)
    assert_empty emitted, "typed characters are consumed"
  end

  def test_best_match_comes_first
    s = filtering(%w[trusty Rust])
    type(s, "rust")
    assert_equal %w[Rust trusty], list(s)
  end

  # --- cursor ---

  def test_typing_puts_the_cursor_on_the_best_match
    s = filtering
    type(s, "go")
    assert_equal "Go", s.current
    assert_equal 3, s.cursor, "cursor is an index into the app's items"
  end

  def test_up_and_down_move_through_the_matches_in_shown_order
    s = filtering(%w[trusty Ruby Rust crust])
    type(s, "rus")
    assert_equal %w[Rust trusty crust], list(s)
    s.on_key(key(:down))
    assert_equal "trusty", s.current
    s.on_key(key(:down))
    s.on_key(key(:down))
    assert_equal "crust", s.current, "down stops at the last match"
    s.on_key(key(:up))
    s.on_key(key(:up))
    s.on_key(key(:up))
    assert_equal "Rust", s.current, "up stops at the first match"
  end

  def test_the_cursor_row_is_the_one_highlighted
    s = filtering(%w[trusty Ruby Rust crust])
    type(s, "rus")
    s.on_key(key(:down))
    rows(s)
    assert_equal theme.selection, buffer.cell(x: 0, y: 2).style.bg
    refute_equal theme.selection, buffer.cell(x: 0, y: 1).style.bg
  end

  # --- SelectedEvent ---

  def test_enter_emits_the_index_into_the_apps_items_not_the_shown_row
    s = filtering
    emitted = capture_emits(s)
    type(s, "crys")
    s.on_key(key(:enter))
    assert_equal 1, emitted.size
    assert_equal 4, emitted.first.index
    assert_equal "Crystal", emitted.first.item
    assert_same s.items[emitted.first.index], emitted.first.item
  end

  # --- Backspace and Escape ---

  def test_backspace_widens_the_filter
    s = filtering
    type(s, "rus")
    emitted = capture_emits(s)
    s.on_key(key(:backspace))
    assert_equal "ru", s.query
    assert_equal %w[Ruby Rust], list(s)
    assert_empty emitted
  end

  def test_backspace_deletes_a_whole_grapheme_cluster
    s = filtering(%W[cafe\u0301 cafe])
    type(s, "cafe\u0301")
    s.on_key(key(:backspace))
    assert_equal "caf", s.query, "e and its combining accent go together"
  end

  def test_backspace_with_no_query_bubbles
    s = filtering
    emitted = capture_emits(s)
    s.on_key(key(:backspace))
    assert_equal [key(:backspace)], emitted
  end

  def test_escape_clears_the_query_and_shows_every_item
    s = filtering
    type(s, "ru")
    emitted = capture_emits(s)
    s.on_key(key(:escape))
    assert_equal "", s.query
    assert_equal LANGUAGES.first(4), list(s)
    assert_empty emitted, "an Escape that clears the query is consumed"
  end

  def test_escape_with_no_query_bubbles
    s = filtering
    emitted = capture_emits(s)
    s.on_key(key(:escape))
    assert_equal [key(:escape)], emitted
  end

  def test_clearing_the_query_leaves_the_cursor_on_the_item_it_was_on
    s = filtering
    type(s, "go")
    s.on_key(key(:escape))
    assert_equal "Go", s.current
  end

  # --- other keys ---

  def test_ctrl_and_alt_chords_bubble_as_shortcuts
    s = filtering
    emitted = capture_emits(s)
    s.on_key(key("q", ctrl: true))
    s.on_key(key("x", alt: true))
    assert_equal [key("q", ctrl: true), key("x", alt: true)], emitted
    assert_equal "", s.query
  end

  def test_space_is_typed_into_the_query
    s = filtering(["Visual Basic", "Ruby"])
    type(s, "l b")
    assert_equal "l b", s.query
    assert_equal ["Visual Basic"], list(s)
  end

  def test_shifted_letters_are_typed
    s = filtering
    s.on_key(key("G", shift: true))
    assert_equal "G", s.query
  end

  def test_paste_appends_to_the_query_on_one_line
    s = filtering
    s.on_paste(Thaum::PasteEvent.new(text: "cry\nst"))
    assert_equal "cry st", s.query
  end

  def test_paste_without_filter_bubbles_as_before
    s = Thaum::Select.new(items: LANGUAGES.dup)
    emitted = capture_emits(s)
    paste = Thaum::PasteEvent.new(text: "ru")
    s.on_paste(paste)
    assert_equal [paste], emitted
    assert_equal LANGUAGES.first(5), rows(s)
  end

  # --- no matches ---

  def test_no_matches_shows_a_message_in_the_list
    s = filtering
    type(s, "zzz")
    assert_equal "no matches", list(s).first.strip
    assert_equal 1, list(s).size
  end

  def test_no_matches_has_no_current_item_and_enter_emits_nothing
    s = filtering
    type(s, "zzz")
    emitted = capture_emits(s)
    assert_nil s.current
    s.on_key(key(:enter))
    s.on_key(key(:down))
    s.on_key(key(:up))
    assert_empty emitted
    assert_includes 0...s.items.length, s.cursor, "the cursor still names a real item"
  end

  def test_widening_from_no_matches_puts_the_cursor_on_the_best_match
    s = filtering
    type(s, "goz")
    s.on_key(key(:backspace))
    assert_equal "Go", s.current
  end

  # --- query line ---

  def test_query_line_shows_what_was_typed
    s = filtering
    type(s, "ru")
    assert_equal "/ru", rows(s).first
  end

  def test_empty_query_line_shows_a_hint
    s = filtering
    assert_equal "/ type to filter", rows(s).first
    assert_equal theme.dim, buffer.cell(x: 2, y: 0).style.fg
  end

  def test_terminal_cursor_sits_after_the_query_when_focused
    s = filtering
    s.define_singleton_method(:focused?) { true }
    type(s, "ru")
    rows(s)
    assert_equal [3, 0], buffer.cursor
  end

  def test_terminal_cursor_is_not_placed_when_unfocused
    s = filtering
    type(s, "ru")
    rows(s)
    assert_nil buffer.cursor
  end

  # --- items changing under a filter ---

  def test_items_writer_refilters_and_keeps_the_cursor_on_a_match
    s = filtering
    type(s, "ru")
    s.items = %w[Go Rust Python Ruby]
    assert_equal %w[Rust Ruby], list(s)
    assert_includes %w[Rust Ruby], s.current
  end

  def test_in_place_change_refilters_and_moves_the_cursor_onto_a_match
    s = filtering
    type(s, "ru")
    s.on_key(key(:down)) # on Rust, index 2
    s.items.replace(%w[Ruby Go Python Rusty])
    assert_equal %w[Ruby Rusty], list(s)
    assert_equal "Ruby", s.current
    emitted = capture_emits(s)
    s.on_key(key(:enter))
    assert_equal [0, "Ruby"], [emitted.first.index, emitted.first.item]
  end

  def test_in_place_change_to_no_matches_leaves_no_current_item
    s = filtering
    type(s, "ru")
    s.items.replace(%w[Go Python])
    assert_nil s.current
    assert_equal ["no matches"], list(s).map(&:strip)
  end
end
