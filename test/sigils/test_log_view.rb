# frozen_string_literal: true

require "test_helper"
require "minitest/mock"
require "thaum/minitest"

# Thaum::LogView, the sigil.
class TestLogViewSigil < Minitest::Test
  Style = Thaum::Rendering::Style

  def theme = Thaum::Themes[:catppuccin_mocha]

  def render(view, width: 20, height: 3)
    @buffer = Thaum::Rendering::Buffer.new(width: width, height: height)
    canvas  = Thaum::Rendering::Canvas.new(buffer: @buffer,
                                           rect: Thaum::Rect.new(x: 0, y: 0, width: width, height: height))
    view.render(canvas: canvas, theme: theme)
    @buffer
  end

  def screen(view, **) = render(view, **).to_text_snapshot.lines.map { "#{_1.rstrip}\n" }.join

  def row(y) = @buffer.row_text(y: y).rstrip

  def key(view, name) = view.on_key(Thaum::KeyEvent.new(key: name))

  def wheel(view, button)
    view.on_mouse(Thaum::MouseEvent.new(button: button, action: :press, abs_x: 0, abs_y: 0))
  end

  def numbered(count) = (1..count).map { "line #{_1}" }

  # --- append ---

  def test_starts_empty_and_following
    view = Thaum::LogView.new

    assert_equal 0, view.size
    assert_predicate view, :follow?
  end

  def test_append_accepts_a_string_or_an_array_of_strings
    view = Thaum::LogView.new
    view.append("one")
    view.append(%w[two three])

    assert_equal %w[one two three], view.lines.map(&:content)
  end

  def test_append_splits_a_string_on_line_breaks
    view = Thaum::LogView.new
    view.append("a\nb\r\nc\n")

    assert_equal %w[a b c], view.lines.map(&:content)
  end

  def test_an_array_of_styled_runs_is_one_line
    runs = [["ERR ", Style.new(fg: "#ff0000")], ["boom", Style.new]]
    view = Thaum::LogView.new
    view.append(runs)

    assert_equal 1, view.size
    assert_equal runs, view.lines.first.content
  end

  def test_an_array_of_run_lists_is_several_lines
    view = Thaum::LogView.new
    view.append([[["a", Style.new]], [["b", Style.new]]])

    assert_equal 2, view.size
  end

  def test_runs_whose_first_style_is_nil_are_one_line
    runs = [["INFO ", nil], ["disk full", Style.new(fg: :red)]]
    view = Thaum::LogView.new
    view.append(runs)

    assert_equal 1, view.size
    assert_equal runs, view.lines.first.content
  end

  def test_runs_whose_first_style_is_a_theme_token_are_one_line
    runs = [["WARN ", :warning_fg], ["slow", nil]]
    view = Thaum::LogView.new
    view.append(runs)

    assert_equal 1, view.size
    assert_equal runs, view.lines.first.content
  end

  def test_an_array_of_string_arrays_is_still_several_lines
    view = Thaum::LogView.new
    view.append([%w[a b], ["c"]])

    assert_equal %w[a b c], view.lines.map(&:content)
  end

  def test_rejects_a_run_style_that_is_not_a_style_or_a_theme_token
    view = Thaum::LogView.new

    error = assert_raises(ArgumentError) { view.append([["a", nil], ["b", :not_a_theme_field]]) }
    assert_match(/\ALogView run style: must be nil, a Rendering::Style or a Theme token \(.*error_fg.*\), got :not_a/,
                 error.message)
    assert_equal 0, view.size
  end

  def test_rejects_runs_mixed_with_plain_lines
    view = Thaum::LogView.new

    error = assert_raises(ArgumentError) { view.append([["a", Style.new], "plain"]) }
    assert_match(/LogView append: .*runs/, error.message)
    assert_equal 0, view.size
  end

  def test_rejects_malformed_runs_instead_of_splitting_them_into_lines
    view = Thaum::LogView.new

    [[["a", Style.new, "extra"]], [[123, :warning_fg]], ["a", Style.new(fg: :red)], ["x", :error_fg]].each do |input|
      error = assert_raises(ArgumentError, input.inspect) { view.append(input) }
      assert_match(/LogView append: .*runs/, error.message)
    end
    assert_equal 0, view.size
  end

  def test_append_requests_a_render
    app = Minitest::Mock.new
    app.expect(:request_render, nil)
    view = Thaum::LogView.new
    view.thaum_app = app
    view.append("x")

    app.verify
  end

  def test_rejects_a_style_that_is_neither_a_style_nor_a_theme_token
    view = Thaum::LogView.new

    error = assert_raises(ArgumentError) { view.append("x", style: :not_a_theme_field) }
    assert_match(/\ALogView style: must be a Rendering::Style or a Theme token \(.*error_fg.*\), got :not_a_theme/,
                 error.message)
  end

  # --- max_lines ---

  def test_max_lines_drops_the_oldest
    view = Thaum::LogView.new(max_lines: 3)
    view.append(numbered(5))

    assert_equal ["line 3", "line 4", "line 5"], view.lines.map(&:content)
  end

  def test_max_lines_must_be_positive
    assert_raises(ArgumentError) { Thaum::LogView.new(max_lines: 0) }
  end

  def test_eviction_keeps_a_scrolled_view_on_the_same_lines
    view = Thaum::LogView.new(max_lines: 10)
    view.append(numbered(10))
    render(view)
    key(view, :home)
    3.times { key(view, :down) }
    render(view)
    assert_equal "line 4", row(0)

    view.append(["line 11", "line 12"])
    render(view)

    assert_equal "line 4", row(0)
  end

  # --- passing arrows on at the edges ---

  def capture_emits(view)
    emitted = []
    view.define_singleton_method(:emit) { |e| emitted << e }
    emitted
  end

  def test_up_at_the_top_is_passed_on
    view = Thaum::LogView.new
    view.append(numbered(5))
    render(view)
    key(view, :up)
    key(view, :up)
    key(view, :up)
    emitted = capture_emits(view)
    event = Thaum::KeyEvent.new(key: :up)
    view.on_key(event)

    assert_equal 1, emitted.length
    assert_same event, emitted.first
    refute_predicate view, :follow?
    assert_equal "line 1", (render(view) && row(0))
  end

  def test_down_at_the_end_is_passed_on_and_keeps_following
    view = Thaum::LogView.new
    view.append(numbered(5))
    render(view)
    emitted = capture_emits(view)
    event = Thaum::KeyEvent.new(key: :down)
    view.on_key(event)

    assert_equal 1, emitted.length
    assert_same event, emitted.first
    assert_predicate view, :follow?
  end

  def test_up_and_down_pass_on_when_everything_fits
    view = Thaum::LogView.new
    view.append("only")
    render(view)
    emitted = capture_emits(view)
    key(view, :up)
    key(view, :down)

    assert_equal %i[up down], emitted.map(&:key)
    assert_predicate view, :follow?
  end

  def test_arrows_that_can_still_scroll_are_consumed
    view = Thaum::LogView.new
    view.append(numbered(5))
    render(view)
    emitted = capture_emits(view)
    key(view, :up)
    key(view, :down)

    assert_empty emitted
  end

  def test_shift_up_at_the_top_is_not_passed_on
    view = Thaum::LogView.new
    view.append(numbered(5))
    render(view)
    3.times { key(view, :up) }
    emitted = capture_emits(view)
    view.on_key(Thaum::KeyEvent.new(key: :up, shift: true))

    assert_empty emitted
    assert_equal "line 1", (render(view) && row(0))
  end

  def test_shift_down_at_the_end_is_not_passed_on
    view = Thaum::LogView.new
    view.append(numbered(5))
    render(view)
    emitted = capture_emits(view)
    view.on_key(Thaum::KeyEvent.new(key: :down, shift: true))

    assert_empty emitted
    assert_predicate view, :follow?
  end

  # --- following ---

  def test_follows_the_tail
    view = Thaum::LogView.new
    view.append(numbered(5))

    assert_equal "line 3\nline 4\nline 5\n", screen(view)

    view.append("line 6")

    assert_equal "line 4\nline 5\nline 6\n", screen(view)
  end

  def test_short_content_draws_from_the_top
    view = Thaum::LogView.new
    view.append("only")

    assert_equal "only\n\n\n", screen(view)
  end

  def test_scrolling_up_stops_following
    view = Thaum::LogView.new
    view.append(numbered(5))
    render(view)
    key(view, :up)

    refute_predicate view, :follow?
    view.append("line 6")

    assert_equal "line 2", (render(view) && row(0))
  end

  def test_scrolling_up_works_before_the_first_render_using_the_rect
    view = Thaum::LogView.new
    view.rect = Thaum::Rect.new(x: 0, y: 0, width: 20, height: 3)
    view.append(numbered(5))
    key(view, :up)

    refute_predicate view, :follow?
    render(view)
    assert_equal "line 2", row(0)
  end

  def test_scrolling_back_to_the_bottom_resumes_following
    view = Thaum::LogView.new
    view.append(numbered(5))
    render(view)
    key(view, :up)
    key(view, :down)

    assert_predicate view, :follow?
    view.append("line 6")

    assert_equal "line 6", (render(view) && row(2))
  end

  def test_end_resumes_following
    view = Thaum::LogView.new
    view.append(numbered(20))
    render(view)
    key(view, :home)
    refute_predicate view, :follow?

    key(view, :end)

    assert_predicate view, :follow?
  end

  def test_up_when_everything_fits_keeps_following
    view = Thaum::LogView.new
    view.append(%w[a b])
    render(view)
    key(view, :up)

    assert_predicate view, :follow?
  end

  def test_page_keys_move_by_a_screen
    view = Thaum::LogView.new
    view.append(numbered(20))
    render(view)
    key(view, :page_up)
    render(view)

    assert_equal "line 15", row(0)
    key(view, :page_down)
    assert_predicate view, :follow?
  end

  def test_wheel_up_stops_following_and_wheel_down_resumes
    view = Thaum::LogView.new
    view.append(numbered(20))
    render(view)
    wheel(view, :wheel_up)
    render(view)

    refute_predicate view, :follow?
    assert_equal "line 15", row(0)

    wheel(view, :wheel_down)
    assert_predicate view, :follow?
  end

  def test_unhandled_keys_and_mouse_bubble
    view    = Thaum::LogView.new
    emitted = []
    view.define_singleton_method(:emit) { |e| emitted << e }
    key(view, "q")
    view.on_mouse(Thaum::MouseEvent.new(button: :left, action: :press, abs_x: 0, abs_y: 0))

    assert_equal 2, emitted.size
  end

  def test_clear_empties_and_follows
    view = Thaum::LogView.new
    view.append(numbered(20))
    render(view)
    key(view, :home)
    view.clear

    assert_equal 0, view.size
    assert_predicate view, :follow?
  end

  # --- review follow-ups ---

  def test_an_empty_string_is_a_blank_line
    view = Thaum::LogView.new
    view.append(["first", "", "last"])
    view.append("")

    assert_equal ["first", "", "last", ""], view.lines.map(&:content)
  end

  def test_an_empty_array_appends_nothing
    view = Thaum::LogView.new
    view.append([])

    assert_equal 0, view.size
  end

  def test_buffered_text_cannot_be_changed_through_lines
    view = Thaum::LogView.new
    view.append("original")

    assert_raises(FrozenError) { view.lines.first.content.replace("changed") }
  end

  def test_buffered_runs_cannot_be_changed_through_lines
    view = Thaum::LogView.new
    view.append([["run", Style.new]])

    assert_raises(FrozenError) { view.lines.first.content.clear }
    assert_raises(FrozenError) { view.lines.first.content.first[0].replace("x") }
  end

  def test_reusing_the_callers_string_or_runs_does_not_change_buffered_lines
    text = +"keep"
    runs = [[+"also", Style.new]]
    view = Thaum::LogView.new
    view.append(text)
    view.append(runs)
    text.replace("gone")
    runs.first[0].replace("gone")
    runs.clear

    assert_equal "keep", view.lines[0].content
    assert_equal [["also", Style.new]], view.lines[1].content
  end

  def test_a_resize_while_paused_keeps_eviction_on_the_shown_lines
    view = Thaum::LogView.new(max_lines: 10)
    view.append(numbered(10))
    render(view)
    key(view, :home)
    5.times { key(view, :down) }
    render(view, height: 8)
    assert_equal "line 3", row(0)

    view.append("line 11")
    render(view, height: 8)

    assert_equal "line 3", row(0)
  end

  # --- drawing ---

  def test_untrusted_text_is_sanitized
    view = Thaum::LogView.new
    view.append("a\e[2Jb\tc")

    assert_equal "a␛[2Jb␉c", (render(view) && row(0))
  end

  def test_styled_runs_are_sanitized
    view = Thaum::LogView.new
    view.append([["x\ey", Style.new]])

    assert_equal "x␛y", (render(view) && row(0))
  end

  def test_theme_token_colors_a_line
    view = Thaum::LogView.new
    view.append("boom", style: :error_fg)
    render(view)

    assert_equal theme.error_fg, @buffer.cell(x: 0, y: 0).style.fg
  end

  def test_style_object_colors_a_line_with_theme_defaults_for_missing_colors
    view = Thaum::LogView.new
    view.append("loud", style: Style.new(bold: true))
    render(view)
    style = @buffer.cell(x: 0, y: 0).style

    assert style.bold
    assert_equal theme.fg, style.fg
    assert_equal theme.bg, style.bg
  end

  def test_runs_without_colors_get_the_theme_colors
    view = Thaum::LogView.new
    view.append([["a", Style.new]])
    render(view)

    assert_equal theme.bg, @buffer.cell(x: 0, y: 0).style.bg
  end

  def test_a_theme_token_run_is_resolved_against_the_current_theme
    view = Thaum::LogView.new
    view.append([["!", :error_fg], ["ok", nil]])
    render(view)

    assert_equal theme.error_fg, @buffer.cell(x: 0, y: 0).style.fg
    assert_equal theme.fg, @buffer.cell(x: 1, y: 0).style.fg
    assert_equal theme.bg, @buffer.cell(x: 1, y: 0).style.bg

    other = Thaum::Themes[:nord]
    @buffer = Thaum::Rendering::Buffer.new(width: 20, height: 3)
    view.render(canvas: Thaum::Rendering::Canvas.new(buffer: @buffer,
                                                     rect: Thaum::Rect.new(x: 0, y: 0, width: 20, height: 3)),
                theme: other)

    assert_equal other.error_fg, @buffer.cell(x: 0, y: 0).style.fg
  end

  def test_paused_marker_is_highlighted_so_it_shows_without_color
    view = Thaum::LogView.new
    view.append(numbered(20))
    render(view)
    key(view, :page_up)
    render(view, width: 20)

    assert_includes row(2), "3 more"
    assert @buffer.cell(x: 19, y: 2).style.highlight
  end

  def test_snapshot_following
    view = Thaum::LogView.new
    view.append(numbered(6))
    view.append("WARN slow", style: :warning_fg)

    assert_snapshot(actual: render(view, width: 20, height: 4).to_ansi_snapshot, name: "log_view/following")
  end

  def test_snapshot_paused
    view = Thaum::LogView.new
    view.append(numbered(12))
    render(view, height: 4)
    key(view, :page_up)

    assert_snapshot(actual: render(view, width: 20, height: 4).to_ansi_snapshot, name: "log_view/paused")
  end
end
