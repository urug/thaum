# frozen_string_literal: true

require "test_helper"
require "thaum/minitest"
require "stringio"

class TestProgressBarWidget < Minitest::Test
  def buffer(w: 10, h: 1) = Thaum::Rendering::Buffer.new(width: w, height: h)

  def canvas(buf)
    Thaum::Rendering::Canvas.new(buffer: buf,
                                 rect: Thaum::Rect.new(x: 0, y: 0, width: buf.width, height: buf.height))
  end

  def theme = Thaum::Themes[:catppuccin_mocha]

  def tick(delta) = Thaum::TickEvent.new(time: 0.0, delta: delta)

  def filled_cells(buf:, y: 0)
    (0...buf.width).count { |x| buf.cell(x: x, y: y).style.bg == theme.accent }
  end

  def test_focusable_is_false
    refute Thaum::ProgressBar.new.focusable?
  end

  def test_zero_value_renders_no_filled_cells
    bar = Thaum::ProgressBar.new(value: 0.0)
    buf = buffer
    bar.render(canvas: canvas(buf), theme: theme)
    assert_equal 0, filled_cells(buf: buf)
  end

  def test_full_value_fills_all_cells
    bar = Thaum::ProgressBar.new(value: 1.0)
    buf = buffer
    bar.render(canvas: canvas(buf), theme: theme)
    assert_equal buf.width, filled_cells(buf: buf)
  end

  def test_half_value_fills_half
    bar = Thaum::ProgressBar.new(value: 0.5)
    buf = buffer
    bar.render(canvas: canvas(buf), theme: theme)
    assert_equal 5, filled_cells(buf: buf)
  end

  def test_value_clamps_below_zero
    bar = Thaum::ProgressBar.new(value: -0.5)
    buf = buffer
    bar.render(canvas: canvas(buf), theme: theme)
    assert_equal 0, filled_cells(buf: buf)
  end

  def test_value_clamps_above_one
    bar = Thaum::ProgressBar.new(value: 1.5)
    buf = buffer
    bar.render(canvas: canvas(buf), theme: theme)
    assert_equal buf.width, filled_cells(buf: buf)
  end

  def test_value_is_writable
    bar = Thaum::ProgressBar.new(value: 0.0)
    bar.value = 0.25
    buf = buffer
    bar.render(canvas: canvas(buf), theme: theme)
    assert_in_delta 2.5, filled_cells(buf: buf), 0.5 # rounds to 2 or 3
  end

  def test_indeterminate_shows_fill_during_visible_phase
    bar = Thaum::ProgressBar.new(indeterminate: true)
    buf = buffer
    # Walk the offset into the visible portion of the cycle.
    10.times { bar.on_tick(tick(0.1)) }
    bar.render(canvas: canvas(buf), theme: theme)
    cells = filled_cells(buf: buf)
    assert_operator cells, :>, 0,             "indeterminate must show fill during the visible phase"
    assert_operator cells, :<=, buf.width,    "indeterminate fill must not exceed the bar"
  end

  def test_indeterminate_does_not_use_value
    # value=1.0 would fill the whole bar in determinate mode. Indeterminate
    # ignores value, so initial frame (offset=0) shows nothing yet — the
    # block has not entered the bar.
    bar = Thaum::ProgressBar.new(indeterminate: true, value: 1.0)
    buf = buffer
    bar.render(canvas: canvas(buf), theme: theme)
    assert_equal 0, filled_cells(buf: buf), "indeterminate at offset=0 must not render any value-based fill"
  end

  def test_indeterminate_advances_on_tick
    bar = Thaum::ProgressBar.new(indeterminate: true)
    before = bar.instance_variable_get(:@offset)
    bar.on_tick(tick(0.3))
    after = bar.instance_variable_get(:@offset)
    assert_operator after, :>, before
  end

  def test_determinate_ignores_tick
    bar = Thaum::ProgressBar.new(value: 0.5)
    before = bar.instance_variable_get(:@offset)
    bar.on_tick(tick(0.3))
    after = bar.instance_variable_get(:@offset)
    assert_equal before, after
  end

  def test_value_assignment_requests_render
    bar = Thaum::ProgressBar.new(value: 0.0)
    rerendered = false
    bar.define_singleton_method(:request_render) { rerendered = true }
    bar.value = 0.5

    assert rerendered
    assert_in_delta 0.5, bar.value
  end

  def test_equal_value_assignment_does_not_request_render
    bar = Thaum::ProgressBar.new(value: 0.5)
    rerendered = false
    bar.define_singleton_method(:request_render) { rerendered = true }
    bar.value = 0.5

    refute rerendered
  end

  # ----- Label ---------------------------------------------------------

  # [fg, bg] as a truecolor terminal shows them: the renderer reverses a
  # highlighted cell whose fg or bg is a palette name.
  def shown(style)
    pair = [style.fg, style.bg]
    style.highlight && pair.any?(Symbol) ? pair.reverse : pair
  end

  def render_bar(bar, w: 10, h: 1, with: theme)
    buf = buffer(w: w, h: h)
    bar.render(canvas: canvas(buf), theme: with)
    buf
  end

  def test_label_is_centered_over_the_bar
    buf = render_bar(Thaum::ProgressBar.new(value: 0.0, label: "ab"))
    assert_equal "    ab    ", buf.row_text(y: 0)
  end

  # "abcd" sits on columns 3-6 and the fill covers 0-4, so a and b are on
  # the fill and c and d are off it.
  def test_label_cells_on_the_fill_take_the_color_that_contrasts_with_it
    buf = render_bar(Thaum::ProgressBar.new(value: 0.5, label: "abcd"))
    on  = [3, 4].map { |x| buf.cell(x: x, y: 0).style }
    off = [5, 6].map { |x| buf.cell(x: x, y: 0).style }

    assert(on.all? { |st| st.fg == theme.bg && st.bg == theme.accent }, on.inspect)
    assert(off.all? { |st| st.fg == theme.fg && st.bg == theme.bg }, off.inspect)
  end

  # A dark accent in a dark theme: fg, not bg, is the one that reads on it.
  def test_label_on_the_fill_takes_fg_when_fg_contrasts_more
    dark = theme.with(accent: "#303040")
    buf  = render_bar(Thaum::ProgressBar.new(value: 1.0, label: "ab"), with: dark)

    assert_equal dark.fg, buf.cell(x: 4, y: 0).style.fg
  end

  # Named 16-color themes too: black would not read on a blue fill.
  def test_label_on_the_fill_compares_named_colors
    named = theme.with(bg: :black, fg: :white, accent: :blue)
    buf   = render_bar(Thaum::ProgressBar.new(value: 1.0, label: "ab"), with: named)

    assert_equal %i[white blue], shown(buf.cell(x: 4, y: 0).style)
  end

  # The renderer draws a highlighted cell in a palette name reversed at
  # every color depth, so in an ANSI theme the label on the fill must still
  # show on the fill's color, not cut a hole in the bar.
  def test_label_on_the_fill_shows_on_the_fill_in_an_ansi_theme
    %i[ansi_dark ansi_light].each do |name|
      ansi = Thaum::Themes[name]
      buf  = render_bar(Thaum::ProgressBar.new(value: 0.5, label: "abcd"), with: ansi)

      assert_equal [ansi.bg, ansi.accent], shown(buf.cell(x: 3, y: 0).style), "#{name} label on the fill"
      assert_equal [ansi.fg, ansi.bg], shown(buf.cell(x: 6, y: 0).style), "#{name} label off the fill"
    end
  end

  def test_percent_label_shows_the_value
    buf = render_bar(Thaum::ProgressBar.new(value: 0.42, label: :percent))
    assert_equal "   42%    ", buf.row_text(y: 0)
  end

  # Rounding would show 100% on a bar that hasn't finished.
  def test_percent_label_rounds_down
    buf = render_bar(Thaum::ProgressBar.new(value: 0.999, label: :percent))
    assert_equal "99%", buf.row_text(y: 0).strip
  end

  # 0.29 * 100 is 28.999999999999996 in floating point.
  def test_percent_label_is_not_pushed_down_by_float_error
    assert_equal "29%", render_bar(Thaum::ProgressBar.new(value: 0.29, label: :percent)).row_text(y: 0).strip
  end

  # Rounding to 9 places alone would carry this up to 100%.
  def test_percent_label_shows_100_only_when_done
    assert_equal "99%", render_bar(Thaum::ProgressBar.new(value: 0.999999999999, label: :percent)).row_text(y: 0).strip
  end

  def test_percent_label_follows_the_clamped_value
    assert_equal "100%", render_bar(Thaum::ProgressBar.new(value: 1.5, label: :percent)).row_text(y: 0).strip
    assert_equal "0%", render_bar(Thaum::ProgressBar.new(value: -1.0, label: :percent)).row_text(y: 0).strip
  end

  # Two wide glyphs are four columns, so they start at column 3, not 4.
  # The fill covers 0-3: 日 starts on it and takes its style in both its
  # columns; 本 starts off it.
  def test_label_is_measured_in_display_columns
    buf = render_bar(Thaum::ProgressBar.new(value: 0.4, label: "日本"))

    assert_equal "日", buf.cell(x: 3, y: 0).char
    assert_equal "本", buf.cell(x: 5, y: 0).char
    assert_equal [theme.bg, theme.accent], [buf.cell(x: 4, y: 0).style.fg, buf.cell(x: 4, y: 0).style.bg]
    assert_equal [theme.fg, theme.bg], [buf.cell(x: 5, y: 0).style.fg, buf.cell(x: 5, y: 0).style.bg]
  end

  # As Panel clips its title: from the left, dropping a wide glyph that
  # would straddle the edge.
  def test_label_wider_than_the_bar_is_clipped
    assert_equal "abcd", render_bar(Thaum::ProgressBar.new(label: "abcdef"), w: 4).row_text(y: 0)
  end

  def test_label_drops_a_wide_glyph_that_would_straddle_the_right_edge
    assert_equal "abc ", render_bar(Thaum::ProgressBar.new(label: "abc日"), w: 4).row_text(y: 0)
  end

  # A clipped number would be a wrong one: 100% in two columns reads 10.
  def test_percent_label_wider_than_the_bar_is_left_out
    assert_equal "   ", render_bar(Thaum::ProgressBar.new(value: 1.0, label: :percent), w: 3).row_text(y: 0)
  end

  def test_label_sits_on_the_middle_row_of_a_taller_bar
    buf = render_bar(Thaum::ProgressBar.new(label: "ab"), h: 3)
    assert_equal(["", "ab", ""], (0..2).map { |y| buf.row_text(y: y).strip })
  end

  # After 10 ticks the block covers columns 4-9, under "ab" at 4-5.
  def test_label_over_the_indeterminate_block_contrasts_with_it
    bar = Thaum::ProgressBar.new(indeterminate: true, label: "ab")
    10.times { bar.on_tick(tick(0.1)) }
    buf = render_bar(bar)

    assert_equal "    ab    ", buf.row_text(y: 0)
    assert_equal [theme.bg, theme.accent], [buf.cell(x: 4, y: 0).style.fg, buf.cell(x: 4, y: 0).style.bg]
  end

  # An indeterminate bar has no value to show.
  def test_percent_label_is_left_out_of_an_indeterminate_bar
    bar = Thaum::ProgressBar.new(indeterminate: true, value: 0.5, label: :percent)
    assert_equal " " * 10, render_bar(bar).row_text(y: 0)
  end

  def test_label_assignment_requests_render
    bar = Thaum::ProgressBar.new
    rerendered = false
    bar.define_singleton_method(:request_render) { rerendered = true }
    bar.label = :percent

    assert rerendered
    assert_equal :percent, bar.label
  end

  def test_unknown_label_raises
    error = assert_raises(ArgumentError) { Thaum::ProgressBar.new(label: :percentage) }
    assert_match(/ProgressBar label: must be a String, :percent or nil, got :percentage/, error.message)
    assert_raises(ArgumentError) { Thaum::ProgressBar.new.label = 42 }
  end

  # ----- Snapshots of the unlabelled bar -------------------------------

  def snapshot(bar, w: 10, h: 1)
    buf = buffer(w: w, h: h)
    bar.render(canvas: canvas(buf), theme: theme)
    buf.to_ansi_snapshot
  end

  def test_snapshot_unlabelled_values
    { "empty" => 0.0, "half" => 0.5, "full" => 1.0 }.each do |name, value|
      assert_snapshot(actual: snapshot(Thaum::ProgressBar.new(value: value)), name: "progress_bar/#{name}")
    end
  end

  # The buffer snapshot leaves out highlight, which the renderer turns into
  # reverse video at 16 colors and none: these keep it.
  def terminal_snapshot(bar, capability:, w: 10)
    buf = buffer(w: w)
    bar.render(canvas: canvas(buf), theme: theme)
    out = StringIO.new
    Thaum::Rendering::Renderer.new(output: out, capability: capability).render(buf)
    out.string
  end

  def test_snapshot_unlabelled_low_color
    %i[ansi none].each do |capability|
      assert_snapshot(actual: terminal_snapshot(Thaum::ProgressBar.new(value: 0.5), capability: capability),
                      name: "progress_bar/half_#{capability}")
    end
  end

  def test_snapshot_unlabelled_indeterminate
    bar = Thaum::ProgressBar.new(indeterminate: true)
    10.times { bar.on_tick(tick(0.1)) }
    assert_snapshot(actual: snapshot(bar), name: "progress_bar/indeterminate")
  end

  # ----- Snapshots of the labelled bar ---------------------------------

  def test_snapshot_label_across_the_fill_edge
    bar = Thaum::ProgressBar.new(value: 0.42, label: :percent)
    assert_snapshot(actual: snapshot(bar, w: 12), name: "progress_bar/percent")
    %i[ansi none].each do |capability|
      assert_snapshot(actual: terminal_snapshot(bar, capability: capability, w: 12),
                      name: "progress_bar/percent_#{capability}")
    end
  end

  def test_content_size_is_one_row_of_any_width
    assert_equal({ width: nil, height: 1 }, Thaum::ProgressBar.new.content_size(width: 80, height: 24))
  end
end
