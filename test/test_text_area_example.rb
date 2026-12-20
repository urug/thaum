# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/text_area"

# Drives the shipped example through the harness so it can't rot.
class TestTextAreaExample < Minitest::Test
  def run_app(cols: 40, rows: 6, &) = Thaum::Test::Harness.run(TextAreaApp.new, cols:, rows:, &)

  def test_area_is_focused_on_mount
    run_app { |h| assert_kind_of Thaum::TextArea, h.focused }
  end

  def test_enter_starts_a_new_line
    run_app do |h|
      h.type("one").key(:enter).type("two")

      assert_equal "one\ntwo", h.focused.value
      assert_equal %w[one two], h.text.lines.map(&:strip)[1, 2]
    end
  end

  def test_ctrl_s_submits_and_the_app_clears
    run_app do |h|
      h.type("one").key(:enter).type("two").key("s", ctrl: true)

      assert_equal ["one\ntwo"], h.app.submitted
      assert_includes h.text, "Saved note 1 (2 lines)"
      assert_equal "", h.focused.value
    end
  end

  def test_copy_and_cut_report_the_text_and_keep_it
    run_app do |h|
      h.type("two words").key(:left, shift: true).key(:left, shift: true).key("c", alt: true)

      assert_equal "ds", h.app.copied
      assert_equal ["ds"], h.clipboard_writes
      assert_includes h.text, "Copied 2 characters"

      h.key("x", ctrl: true)
      assert_equal "two wor", h.focused.value
      assert_equal %w[ds ds], h.clipboard_writes
    end
  end

  # Through the whole dispatch, so the keys reach the TextArea: Ctrl-Z
  # would suspend instead.
  def test_ctrl_underscore_undoes_and_ctrl_y_redoes
    run_app(cols: 80) do |h|
      h.type("one").key(:enter).type("two").key("_", ctrl: true)
      assert_equal "one\n", h.focused.value

      h.key("_", ctrl: true).key("y", ctrl: true)
      assert_equal "one\n", h.focused.value
      assert_includes h.text, "undo: yes  redo: yes"
    end
  end

  def test_alt_enter_submits
    run_app do |h|
      h.type("hi").key(:enter, alt: true)

      assert_equal ["hi"], h.app.submitted
    end
  end

  def test_arrows_edit_across_lines
    run_app do |h|
      h.type("abcd").key(:enter).type("ef").key(:up).type("X").key(:down).key(:end).type("!")
      h.key("s", ctrl: true)

      assert_equal ["abXcd\nef!"], h.app.submitted
    end
  end

  def test_paste_keeps_line_breaks
    run_app do |h|
      h.type("[]").key(:left).paste("a\r\nb").key("s", ctrl: true)

      assert_equal ["[a\nb]"], h.app.submitted
    end
  end

  def test_scrolls_to_keep_the_cursor_visible
    run_app(rows: 5) do |h| # 3 rows for the area
      (1..5).each { |n| h.type("line#{n}").key(:enter) }
      h.type("last")

      rows = h.text.lines.map(&:strip)
      assert_equal %w[line4 line5 last], rows[1, 3]
      assert_equal [4, 3], h.buffer.cursor
    end
  end

  def test_wide_characters_place_the_cursor
    run_app do |h|
      h.type("漢字😀")

      assert_equal [6, 1], h.buffer.cursor
    end
  end

  def test_click_places_the_cursor
    run_app do |h|
      h.type("abc").key(:enter).type("defg")
      h.mouse(action: :press, button: :left, x: 1, y: 1)
      h.type("X").key("s", ctrl: true)

      assert_equal ["aXbc\ndefg"], h.app.submitted
    end
  end

  def test_ctrl_w_cycles_the_wrap_mode_shown_in_the_status_line
    run_app do |h|
      assert_includes h.text.lines[0], "wrap: none"
      %i[char word none].each do |mode|
        h.key("w", ctrl: true)

        assert_equal mode, h.focused.wrap
        assert_includes h.text.lines[0], "wrap: #{mode}"
      end
    end
  end

  def test_wrapped_long_line_breaks_at_the_view_width
    run_app(cols: 10) do |h|
      h.key("w", ctrl: true).type("abcdefghijkl")

      assert_equal %w[abcdefghij kl], h.text.lines.map(&:strip)[1, 2]
    end
  end

  def test_escape_quits
    run_app do |h|
      h.key(:escape)

      refute h.running?
    end
  end
end
