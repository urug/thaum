# frozen_string_literal: true

require "test_helper"
require "minitest/mock"
require "stringio"
require "thaum/minitest"

class TestSelectFilter < Minitest::Test
  LANGUAGES = %w[Ruby Python Rust Go Crystal].freeze

  def buffer = @buffer ||= Thaum::Rendering::Buffer.new(width: 20, height: 5)

  def canvas
    @canvas ||= Thaum::Rendering::Canvas.new(buffer: buffer,
                                             rect: Thaum::Rect.new(x: 0, y: 0, width: 20, height: 5))
  end

  def theme = @theme ||= Thaum::Themes[:catppuccin_mocha]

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

  # Each screen row as the terminal shows it at capability, with every
  # underlined character wrapped in _ and every reverse-video one in [].
  # Colors are dropped: this is what is left to tell cells apart.
  def screen_attributes(select, capability:)
    rows(select)
    out = StringIO.new
    Thaum::Rendering::Renderer.new(output: out, capability: capability).present(buffer)
    out.string.split(/\e\[\d+;1H/).drop(1).map { |row| decode_attributes(row) }
  end

  def decode_attributes(row)
    sgr = []
    cells = row.scan(/\e\[([\d;?]*)([a-zA-Z])|([^\e])/).filter_map do |params, final, char|
      next mark(char, sgr) if char

      sgr = params == "0" ? [] : sgr | [params] if final == "m"
      nil
    end
    cells.join.gsub("][", "").sub(/ +(\]?)\z/, '\\1')
  end

  def mark(char, sgr)
    char = "_#{char}_" if sgr.include?("4")
    sgr.include?("7") ? "[#{char}]" : char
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

  # An empty query leaves every item in order, so a long list shouldn't pay
  # for matching (or hashing) it on each render and keystroke.
  def test_an_empty_query_never_runs_the_matcher
    s = filtering
    type(s, "r")
    s.on_key(key(:backspace))
    no_matching = ->(*) { flunk "matched with an empty query" }
    Thaum::FuzzyMatcher.stub(:new, no_matching) do
      rows(s)
      s.on_key(key(:down))
      s.on_key(key(:up))
      assert_equal "Ruby", s.current
      s.items = LANGUAGES.reverse
      rows(s)
      s.on_key(key(:enter))
    end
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

  def test_up_at_the_first_match_and_down_at_the_last_are_passed_on
    s = filtering(%w[trusty Ruby Rust crust])
    type(s, "rus")
    emitted = capture_emits(s)
    up = key(:up)
    s.on_key(up)
    assert_same up, emitted.last
    assert_equal "Rust", s.current
    s.on_key(key(:down))
    s.on_key(key(:down))
    assert_equal 1, emitted.size, "arrows that moved the cursor are not passed on"
    down = key(:down)
    s.on_key(down)
    assert_equal "crust", s.current
    assert_equal 2, emitted.size
    assert_same down, emitted.last
  end

  def test_the_last_row_is_the_last_match_not_the_last_item
    s = filtering(%w[Ruby Rust Go Crystal])
    type(s, "ru")
    emitted = capture_emits(s)
    s.on_key(key(:down))
    assert_empty emitted
    s.on_key(key(:down))
    assert_equal 1, emitted.size
  end

  def test_arrows_with_no_matches_are_passed_on
    s = filtering
    type(s, "zzz")
    emitted = capture_emits(s)
    s.on_key(key(:up))
    s.on_key(key(:down))
    assert_equal %i[up down], emitted.map(&:key)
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

  def test_the_list_scrolls_to_keep_the_cursor_row_in_view
    s = filtering((1..5).map { |n| "go #{n}" } + (1..6).map { |n| "ruby #{n}" })
    type(s, "ruby")
    4.times { s.on_key(key(:down)) }
    assert_equal "ruby 5", s.current
    assert_equal ["ruby 2", "ruby 3", "ruby 4", "ruby 5"], list(s), "scrolled by match row, not item index"
  end

  def test_a_one_row_select_shows_only_the_query_line
    s = filtering
    type(s, "ru")
    buffer = Thaum::Rendering::Buffer.new(width: 20, height: 1)
    rect   = Thaum::Rect.new(x: 0, y: 0, width: 20, height: 1)
    s.render(canvas: Thaum::Rendering::Canvas.new(buffer: buffer, rect: rect), theme: theme)
    assert_equal "/ru", buffer.row_text(y: 0).rstrip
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
    assert_empty emitted
    s.on_key(key(:down))
    s.on_key(key(:up))
    assert_equal %i[down up], emitted.map(&:key), "arrows have nowhere to go, so they are passed on"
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

  # A long paste shouldn't cost each render a pass over the query per
  # character dropped: measuring stays linear in the query's length.
  def test_a_long_query_is_measured_once_per_render
    s = filtering
    s.on_paste(Thaum::PasteEvent.new(text: "x" * 1000))
    measured = 0
    real = Thaum.method(:display_width)
    Thaum.stub(:display_width, ->(str) { (measured += str.length) && real.call(str) }) { rows(s) }
    assert_equal "x" * 19, rows(s).first
    assert_operator measured, :<=, 2 * 1001
  end

  def test_a_query_wider_than_the_row_shows_its_end_with_the_cursor_after_it
    s = filtering
    s.define_singleton_method(:focused?) { true }
    type(s, "abcdefghijklmnopqrstuvwxy")
    assert_equal "ghijklmnopqrstuvwxy", rows(s).first
    assert_equal [19, 0], buffer.cursor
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

  def test_in_place_change_of_the_same_length_refilters_between_renders
    s = filtering
    type(s, "ru")
    assert_equal %w[Ruby Rust], list(s)
    s.items[2] = "Rusty"
    s.items[0] = "Go"
    assert_equal %w[Rusty], list(s)
    assert_equal "Rusty", s.current
    s.items[2] = "Python"
    assert_nil s.current, "read before the next render, after one"
  end

  # Matching reads to_s, so a change to an item's text counts as a change
  # to the items even when the item's hash (its identity, by default) stays.
  def test_an_item_whose_text_changes_is_refiltered
    named = Struct.new(:name) do
      def to_s = name
      def hash = object_id
      def eql?(other) = equal?(other)
    end
    ruby = named.new("Ruby")
    s = filtering([ruby, named.new("Go")])
    type(s, "r")
    assert_equal %w[Ruby], list(s)
    ruby.name = "Java"
    assert_nil s.current
    assert_equal ["no matches"], list(s).map(&:strip)
  end

  # A render checks the items for an in-place change once, not per row:
  # an item off screen has its text read once, by that check.
  def test_a_render_checks_the_items_once
    items = Array.new(30) { |i| "item #{i}" }
    reads = 0
    items.last.define_singleton_method(:to_s) do
      reads += 1
      super()
    end
    s = filtering(items)
    type(s, "i")
    rows(s)
    reads = 0
    rows(s)
    assert_equal 1, reads
  end

  # Each cursor read scans the matches, so a render or a move resolves the
  # cursor a fixed number of times, not once per row searched or drawn.
  def test_moving_and_rendering_resolve_the_cursor_a_fixed_number_of_times
    s = filtering(Array.new(200) { |i| "item #{i}" })
    type(s, "i")
    190.times { s.on_key(key(:down)) }
    settles = 0
    filter = s.instance_variable_get(:@filter)
    filter.define_singleton_method(:settle) do |*args|
      settles += 1
      super(*args)
    end
    s.on_key(key(:down))
    rows(s)
    assert_operator settles, :<=, 4
  end

  def test_in_place_change_to_no_matches_leaves_no_current_item
    s = filtering
    type(s, "ru")
    s.items.replace(%w[Go Python])
    assert_nil s.current
    assert_equal ["no matches"], list(s).map(&:strip)
  end

  # --- match highlighting ---

  def test_matched_characters_are_drawn_in_match_fg_and_underlined
    s = filtering(%w[Ruby Rbx])
    type(s, "rb")
    assert_equal %w[Rbx Ruby], list(s), "the cursor is on Rbx, so Ruby's row is unselected"
    assert_equal [theme.match_fg, true], style_at(0, 2)
    assert_equal [theme.fg, false], style_at(1, 2)
    assert_equal [theme.match_fg, true], style_at(2, 2)
    assert_equal [theme.fg, false], style_at(3, 2)
  end

  def test_matched_characters_on_the_cursor_row_keep_the_selection_colors
    s = filtering(%w[Ruby])
    type(s, "rb")
    rows(s)
    cell = buffer.cell(x: 2, y: 1)
    assert_equal [theme.selection_fg, theme.selection, true, true],
                 [cell.style.fg, cell.style.bg, cell.style.underline, cell.style.highlight]
    unmatched = buffer.cell(x: 1, y: 1)
    assert_equal [theme.selection_fg, theme.selection, false, true],
                 [unmatched.style.fg, unmatched.style.bg, unmatched.style.underline, unmatched.style.highlight]
  end

  def test_highlight_follows_a_custom_match_fg
    s = filtering(%w[Ruby Rbx])
    type(s, "rb")
    @theme = theme.with(match_fg: "#abcdef")
    rows(s)
    assert_equal ["#abcdef", true], style_at(0, 2)
  end

  def test_highlight_lands_on_the_column_of_a_wide_character
    s = filtering(%W[\u65E5\u672C\u8A9E])
    type(s, "\u8A9E")
    rows(s)
    assert buffer.cell(x: 4, y: 1).style.underline, "the third wide glyph starts at column 4"
    refute buffer.cell(x: 2, y: 1).style.underline
  end

  def test_a_matched_wide_glyph_that_does_not_fit_clips_the_rest_of_the_row
    s = filtering(%W[\u65E5\u672C\u8A9Eabc])
    type(s, "\u8A9E")
    narrow = Thaum::Rendering::Buffer.new(width: 5, height: 2)
    rect   = Thaum::Rect.new(x: 0, y: 0, width: 5, height: 2)
    s.render(canvas: Thaum::Rendering::Canvas.new(buffer: narrow, rect: rect), theme: theme)
    assert_equal "\u65E5\u672C", narrow.row_text(y: 1).strip
  end

  def test_highlight_lands_on_the_column_after_a_combined_character
    s = filtering(%W[cafe\u0301s])
    type(s, "s")
    rows(s)
    assert buffer.cell(x: 4, y: 1).style.underline, "e and its accent share column 3"
    refute buffer.cell(x: 3, y: 1).style.underline
  end

  def test_binary_items_filter_and_highlight_like_drawn_text
    s = filtering(["caf\xC3\xA9s".b, "Go"])
    type(s, "s")
    assert_equal ["cafés"], list(s)
    assert buffer.cell(x: 4, y: 1).style.underline, "é is one column, as Canvas draws it"
    refute buffer.cell(x: 3, y: 1).style.underline
  end

  def test_unfiltered_rows_have_no_underline
    s = filtering
    rows(s)
    refute(LANGUAGES.first(4).each_index.any? { |i| buffer.cell(x: 0, y: i + 1).style.underline })
  end

  # --- fallbacks: what is left without color ---

  def test_matches_stay_visible_at_16_colors_and_without_color
    %i[ansi none].each do |capability|
      s = filtering(%w[Ruby Rbx Go])
      type(s, "rb")
      screen = screen_attributes(s, capability: capability)
      assert_equal "[_R__b_x]", screen[1], "#{capability}: cursor row is reverse video, matches underlined"
      assert_equal "_R_u_b_y", screen[2], "#{capability}: other rows underline only the matches"
    end
  end

  def test_snapshot_filtered
    s = filtering(%w[Ruby Rbx Go Crystal])
    type(s, "rb")
    rows(s)
    assert_snapshot(actual: buffer.to_ansi_snapshot, name: "select/filtered")
  end

  def test_snapshot_filtered_without_color
    s = filtering(%w[Ruby Rbx Go Crystal])
    type(s, "rb")
    assert_snapshot(actual: screen_attributes(s, capability: :none).join("\n"), name: "select/filtered_no_color")
  end

  def test_snapshot_filtered_at_16_colors
    s = filtering(%w[Ruby Rbx Go Crystal])
    type(s, "rb")
    rows(s)
    out = StringIO.new
    Thaum::Rendering::Renderer.new(output: out, capability: :ansi).present(buffer)
    assert_snapshot(actual: out.string, name: "select/filtered_16_colors")
  end

  def style_at(x, y)
    cell = buffer.cell(x: x, y: y)
    [cell.style.fg, cell.style.underline]
  end
end
