# frozen_string_literal: true

require "test_helper"

class TestTextAreaUndo < Minitest::Test
  def setup
    @now = 0.0
  end

  def key(name, **) = Thaum::KeyEvent.new(key: name, **)
  def shift(name, **) = key(name, shift: true, **)
  def paste(text) = Thaum::PasteEvent.new(text: text)

  def area(value: "", **) = Thaum::TextArea.new(value: value, clock: -> { @now }, **)

  def press(area, *keys)
    keys.each { |k| area.on_key(k.is_a?(Thaum::KeyEvent) ? k : key(k)) }
    area
  end

  def type(area, text) = press(area, *text.each_char.map { |c| c == "\n" ? key(:enter) : key(c) })

  # Everything undo has to put back.
  def state(area) = [area.value, area.cursor, area.selection]

  def recording_emits(area)
    emitted = []
    area.define_singleton_method(:emit) { |e| emitted << e }
    emitted
  end

  def mouse(area, action, x:, y:)
    area.on_mouse(Thaum::MouseEvent.new(button: :left, action: action, x: x, y: y, abs_x: x, abs_y: y))
  end

  def render(area, width: 10, height: 3)
    buffer = Thaum::Rendering::Buffer.new(width: width, height: height)
    canvas = Thaum::Rendering::Canvas.new(buffer: buffer, rect: Thaum::Rect.new(x: 0, y: 0, width:, height:))
    # Defined once: round_trip renders one area many times, and redefining
    # it each call warns under -w.
    area.define_singleton_method(:focused?) { true } unless area.singleton_class.method_defined?(:focused?, false)
    area.render(canvas: canvas, theme: Thaum::Themes[:catppuccin_mocha])
    buffer
  end

  def rows(buffer) = (0...buffer.height).map { |y| buffer.row_text(y: y) }

  def undo_all(area)
    count = 0
    count += 1 while area.undo
    count
  end

  def test_undo_takes_back_a_run_of_typing_and_puts_the_cursor_where_it_was
    a = area(value: "ab")
    press(a, :left)
    type(a, "xyz")
    assert_equal "axyzb", a.value

    a.undo
    assert_equal ["ab", [0, 1], nil], state(a)
  end

  def test_redo_puts_the_run_back_with_the_cursor_after_it
    a = area(value: "ab")
    press(a, :left)
    type(a, "xyz")
    a.undo

    assert a.redo
    assert_equal ["axyzb", [0, 4], nil], state(a)
  end

  def test_nothing_to_undo_or_redo
    a = area(value: "ab")
    refute a.can_undo?
    refute a.can_redo?
    refute a.undo
    refute a.redo
    assert_equal ["ab", [0, 2], nil], state(a)
  end

  def test_can_undo_and_can_redo_follow_the_stacks
    a = type(area, "a")
    assert a.can_undo?
    a.undo
    refute a.can_undo?
    assert a.can_redo?
  end

  # --- What makes a step ---

  def test_enter_is_a_step_of_its_own_and_ends_the_run
    a = type(area, "ab\ncd")
    assert_equal 3, undo_all(a)
    assert_equal ["", [0, 0], nil], state(a)
  end

  def test_undoing_enter_joins_the_lines_back
    a = type(area, "ab\n")
    a.undo
    assert_equal ["ab", [0, 2], nil], state(a)
  end

  def test_a_run_of_backspaces_is_one_step_even_across_a_line_break
    a = area(value: "ab\ncd")
    press(a, :left, :backspace, :backspace, :backspace)
    assert_equal "ad", a.value

    a.undo
    assert_equal ["ab\ncd", [1, 1], nil], state(a)
    refute a.can_undo?
  end

  def test_a_run_of_deletes_is_one_step_even_across_a_line_break
    a = area(value: "ab\ncd")
    press(a, key(:home, ctrl: true), :right, :delete, :delete, :delete)
    assert_equal "ad", a.value

    a.undo
    assert_equal ["ab\ncd", [0, 1], nil], state(a)
    refute a.can_undo?
  end

  def test_backspace_then_delete_are_two_steps
    a = area(value: "abc")
    press(a, :left, :backspace, :delete)
    assert_equal 2, undo_all(a)
  end

  def test_a_paste_is_one_step_and_its_tabs_come_back_out
    a = type(area, "ab")
    a.on_paste(paste("x\ty\nz"))
    assert_equal "abx y\nz", a.value

    a.undo
    assert_equal ["ab", [0, 2], nil], state(a)
    a.redo
    assert_equal ["abx y\nz", [1, 1], nil], state(a)
  end

  def test_typing_after_a_paste_is_a_new_step
    a = area
    a.on_paste(paste("ab"))
    type(a, "cd")
    assert_equal 2, undo_all(a)
  end

  def test_a_paste_that_cleans_to_nothing_records_nothing
    a = area
    a.on_paste(paste("\e"))
    refute a.can_undo?
  end

  def test_a_cut_is_one_step_and_undo_restores_the_selection_without_copying_again
    a = area(value: "abcd")
    press(a, :left, shift(:left), shift(:left))
    selected = a.selection
    emitted = recording_emits(a)
    press(a, key("x", ctrl: true))
    assert_equal "ad", a.value
    assert_equal 1, emitted.length

    a.undo
    assert_equal ["abcd", [0, 1], selected], state(a)
    assert_equal 1, emitted.length
  end

  def test_typing_over_a_selection_is_its_own_step_and_undo_reselects
    a = area(value: "abcd")
    press(a, shift(:left), shift(:left))
    selected = a.selection
    type(a, "xyz")
    assert_equal "abxyz", a.value

    a.undo
    assert_equal ["abx", [0, 3], nil], state(a)
    a.undo
    assert_equal ["abcd", [0, 2], selected], state(a)
  end

  def test_backspace_over_a_selection_restores_it_on_undo
    a = area(value: "ab\ncd")
    press(a, shift(:up))
    selected = a.selection
    press(a, :backspace)
    assert_equal "ab", a.value

    a.undo
    assert_equal ["ab\ncd", [0, 2], selected], state(a)
  end

  def test_select_all_then_typing_undoes_to_the_whole_text_selected
    a = area(value: "abc")
    press(a, key("a", ctrl: true))
    type(a, "z")
    a.undo
    assert_equal ["abc", [0, 3], ([0, 0]...[0, 3])], state(a)
  end

  # --- What ends a run ---

  def test_a_cursor_move_ends_the_run_even_back_to_the_same_place
    a = type(area, "ab")
    press(a, :left, :right)
    type(a, "cd")
    assert_equal 2, undo_all(a)
  end

  def test_a_click_ends_the_run
    a = type(area, "ab")
    mouse(a, :press, x: 2, y: 0)
    type(a, "cd")
    assert_equal 2, undo_all(a)
  end

  def test_a_pause_ends_the_run
    a = type(area, "ab")
    @now += Thaum::TextArea::History::PAUSE + 0.01
    type(a, "cd")
    assert_equal 2, undo_all(a)
  end

  def test_a_new_edit_clears_redo
    a = type(area, "ab")
    a.undo
    type(a, "c")
    refute a.can_redo?
    refute a.redo
    assert_equal "c", a.value
  end

  # --- value= ---

  def test_assigning_the_value_resets_the_history
    a = type(area, "ab")
    a.undo
    a.value = "new"
    refute a.can_undo?
    refute a.can_redo?
  end

  def test_clear_resets_the_history
    a = type(area, "ab")
    a.clear
    refute a.can_undo?
  end

  def test_the_initial_value_is_not_undoable
    refute area(value: "abc").can_undo?
  end

  # --- Keys ---

  def test_ctrl_underscore_undoes_and_ctrl_y_redoes_and_both_are_consumed
    a = type(area, "ab")
    emitted = recording_emits(a)
    press(a, key("_", ctrl: true))
    assert_equal "", a.value
    press(a, key("y", ctrl: true))
    assert_equal "ab", a.value
    assert_empty emitted
  end

  def test_ctrl_alt_underscore_redoes
    a = type(area, "ab")
    a.undo
    press(a, key("_", ctrl: true, alt: true))
    assert_equal "ab", a.value
  end

  def test_the_keys_terminals_send_parse_to_undo_and_redo
    a = type(area, "ab")
    Thaum::Input::Parser.parse("\x1f").each { |e| a.on_key(e) }  # Ctrl-_, Ctrl-/ and Ctrl--
    assert_equal "", a.value
    Thaum::Input::Parser.parse("\x19").each { |e| a.on_key(e) }  # Ctrl-Y
    assert_equal "ab", a.value
    a.undo
    Thaum::Input::Parser.parse("\e\x1f").each { |e| a.on_key(e) } # Ctrl-Alt-_
    assert_equal "ab", a.value
  end

  def test_an_undo_key_with_nothing_to_undo_is_still_consumed
    a = area
    emitted = recording_emits(a)
    press(a, key("_", ctrl: true), key("y", ctrl: true))
    assert_empty emitted
  end

  def test_undo_and_redo_keys_are_configurable
    a = area(undo_keys: [key(:f2)], redo_keys: [key(:f3)])
    type(a, "ab")
    emitted = recording_emits(a)
    press(a, key("_", ctrl: true))
    assert_equal "ab", a.value
    assert_equal [key("_", ctrl: true)], emitted
    press(a, :f2)
    assert_equal "", a.value
    press(a, :f3)
    assert_equal "ab", a.value
  end

  def test_empty_undo_and_redo_keys_let_the_defaults_bubble
    a = type(area(undo_keys: [], redo_keys: []), "ab")
    emitted = recording_emits(a)
    press(a, key("_", ctrl: true), key("y", ctrl: true))
    assert_equal "ab", a.value
    assert_equal [key("_", ctrl: true), key("y", ctrl: true)], emitted
  end

  # --- Render and view ---

  def test_undo_and_redo_request_a_render
    a = type(area, "ab")
    renders = 0
    a.define_singleton_method(:request_render) { renders += 1 }
    a.undo
    a.redo
    assert_equal 2, renders
  end

  def test_undo_scrolls_back_to_the_cursor_after_the_wheel
    a = area(value: [*1..10].join("\n"))
    press(a, key(:home, ctrl: true))
    type(a, "x")
    render(a, height: 3)
    3.times { a.on_mouse(Thaum::MouseEvent.new(button: :wheel_down, action: :scroll, x: 0, y: 0, abs_x: 0, abs_y: 0)) }
    refute_equal "x1", rows(render(a, height: 3)).first.strip

    a.undo
    assert_equal "1", rows(render(a, height: 3)).first.strip
  end

  # --- Wide characters and wrap ---

  def test_wide_and_multi_codepoint_characters_undo_whole
    a = area(value: "日本")
    press(a, :left)
    type(a, "👍🏽é")
    a.on_paste(paste("🇯🇵"))
    assert_equal "日👍🏽é🇯🇵本", a.value

    a.undo
    assert_equal ["日👍🏽é本", [0, 3], nil], state(a)
    a.undo
    assert_equal ["日本", [0, 1], nil], state(a)
    a.redo
    a.redo
    assert_equal ["日👍🏽é🇯🇵本", [0, 4], nil], state(a)
  end

  # A ZWJ typed after an emoji fuses with it into one cluster; undo must
  # still take back exactly what was typed.
  def test_a_character_that_fuses_into_the_cluster_before_it_undoes_cleanly
    a = type(area, "👨")
    @now += 5
    type(a, "\u200D👩")
    assert_equal [0, 1], a.cursor

    a.undo
    assert_equal ["👨", [0, 1], nil], state(a)
  end

  def test_undo_with_soft_wrap_redraws_the_rows_and_the_cursor
    a = area(value: "abcdefgh", wrap: :char)
    render(a, width: 4)
    press(a, key(:home, ctrl: true))
    type(a, "XYZ")
    assert_equal %w[XYZa bcde fgh], rows(render(a, width: 4)).map(&:rstrip)

    a.undo
    buffer = render(a, width: 4)
    assert_equal ["abcd", "efgh", ""], rows(buffer).map(&:rstrip)
    assert_equal [0, 0], buffer.cursor
  end

  def test_undo_with_word_wrap_restores_a_deleted_break
    a = area(value: "one two\nthree", wrap: :word)
    render(a, width: 5, height: 4)
    press(a, key(:home, ctrl: true), :down, :down, :home)
    press(a, :backspace)
    assert_equal "one twothree", a.value

    a.undo
    assert_equal ["one two\nthree", [1, 0], nil], state(a)
    assert_equal ["one", "two", "three", ""], rows(render(a, width: 5, height: 4)).map(&:rstrip)
  end

  # --- Round trip ---

  PIECES = ["a", "b", " ", "é", "日", "👍🏽", "\u200D", "🇯", "🇵", "e\u0301"].freeze
  PASTES = ["xy", "1\n2", "\tz", "日本\n\n👍🏽", "\r\n"].freeze

  # Random user actions, each given the area and the Random: edits, moves,
  # selections, a click and a pause. Typing is weighted up so runs form.
  ACTIONS = [
    *[->(t, a, r) { a.on_key(t.key(PIECES.sample(random: r))) }] * 4,
    ->(t, a, _) { t.press(a, :enter) },
    ->(t, a, _) { t.press(a, :backspace) },
    ->(t, a, _) { t.press(a, :delete) },
    ->(t, a, r) { a.on_paste(t.paste(PASTES.sample(random: r))) },
    ->(t, a, r) { t.press(a, %i[left right up down home end].sample(random: r)) },
    ->(t, a, r) { t.press(a, t.shift(%i[left right up down].sample(random: r))) },
    ->(t, a, _) { t.press(a, t.key("x", ctrl: true)) }, # cut, or nothing without a selection
    ->(t, a, _) { t.press(a, t.key("a", ctrl: true)) },
    ->(t, a, r) { t.mouse(a, :press, x: r.rand(6), y: r.rand(3)) },
    ->(t, _, r) { t.advance(r.rand * 2) }
  ].freeze

  def advance(seconds) = @now += seconds

  # Collects each edit TextArea hands its History, so the test knows which
  # random actions were edits (a paste over an identical selection is one,
  # though the text doesn't change).
  def spy_on_records(area)
    recorded = []
    area.instance_variable_get(:@history).define_singleton_method(:record) do |**kw|
      recorded << kw
      super(**kw)
    end
    recorded
  end

  # For a run of random actions, undoing every step lands exactly on the
  # state before the first edit, every undo on the state before some edit,
  # and redoing every step lands exactly on the state after the last one.
  def test_undoing_everything_restores_the_start_and_redoing_restores_the_end
    %i[none char word].each do |wrap|
      40.times { |seed| round_trip(wrap, Random.new(seed), "wrap: #{wrap}, seed #{seed}") }
    end
  end

  # Runs 60 random actions, noting the state before and after each edit.
  def round_trip(wrap, rng, msg)
    a = area(value: ["héllo wörld", "日本語 👍🏽", "", "end"].join("\n"), wrap: wrap)
    render(a, width: 6, height: 3)
    recorded = spy_on_records(a)
    befores = []
    afters = []
    60.times do
      before = state(a)
      recorded.clear
      ACTIONS.sample(random: rng).call(self, a, rng)
      render(a, width: 6, height: 3) if rng.rand(4).zero?
      next if recorded.empty?

      befores << before
      afters << state(a)
    end
    return if befores.empty?

    assert_includes befores, state(a), msg while a.undo
    assert_equal befores.first, state(a), msg
    a.redo while a.can_redo?
    assert_equal afters.last, state(a), msg
  end
end
