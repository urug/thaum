# frozen_string_literal: true

require "test_helper"

# A Scrollbar as a scrollable Sigil uses it: drawn into a strip of the
# Sigil's canvas, and handed the Sigil's mouse events first.
class TestScrollbar < Minitest::Test
  Extent = Thaum::Scrollbar::Extent

  def theme = Thaum::Themes[:catppuccin_mocha]

  # A 3x10 canvas, the bar in its last column (x 2, y 0..9).
  def buffer = @buffer ||= Thaum::Rendering::Buffer.new(width: 3, height: 10)

  def canvas
    @canvas ||= Thaum::Rendering::Canvas.new(buffer: buffer, rect: Thaum::Rect.new(x: 0, y: 0, width: 3, height: 10))
  end

  def bar_rect = Thaum::Rect.new(x: 2, y: 0, width: 1, height: 10)

  def vbar = @vbar ||= Thaum::Scrollbar.new(axis: :vertical)

  def column(x) = (0...buffer.height).map { |y| buffer.cell(x: x, y: y).char }.join

  def draw(bar = vbar, extent:, rect: bar_rect)
    bar.render(canvas: canvas, rect: rect, theme: theme, extent: extent)
  end

  def press(y, x: 2, button: :left, action: :press)
    Thaum::MouseEvent.new(button: button, action: action, abs_x: x, abs_y: y)
  end

  # Runs the event through the bar; returns [taken?, offsets it yielded].
  def feed(event, extent:, bar: vbar)
    yielded = []
    taken = bar.on_mouse(event, extent: extent) { |offset| yielded << offset }
    [taken, yielded]
  end

  # --- Drawing ---

  def test_draws_the_thumb_over_the_track
    draw(extent: Extent.new(offset: 0, content: 40, viewport: 10))
    assert_equal "███│││││││", column(2)
  end

  def test_thumb_follows_the_offset_to_the_end
    draw(extent: Extent.new(offset: 30, content: 40, viewport: 10))
    assert_equal "│││││││███", column(2)
  end

  def test_draws_a_bare_track_when_everything_fits
    draw(extent: Extent.new(offset: 0, content: 4, viewport: 10))
    assert_equal "││││││││││", column(2)
  end

  def test_draws_only_inside_its_rect
    draw(extent: Extent.new(offset: 0, content: 40, viewport: 10))
    assert_equal " " * 10, column(1)
  end

  def test_colors_come_from_the_theme
    draw(extent: Extent.new(offset: 0, content: 40, viewport: 10))
    assert_equal theme.dim, buffer.cell(x: 2, y: 0).style.fg
    assert_equal theme.border, buffer.cell(x: 2, y: 9).style.fg
  end

  def test_a_horizontal_bar_runs_along_a_row
    hbar = Thaum::Scrollbar.new(axis: :horizontal)
    rect = Thaum::Rect.new(x: 0, y: 9, width: 3, height: 1)
    draw(hbar, rect: rect, extent: Extent.new(offset: 0, content: 9, viewport: 3))
    assert_equal "█──", (0...3).map { |x| buffer.cell(x: x, y: 9).char }.join
  end

  def test_rejects_an_unknown_axis
    assert_raises(ArgumentError) { Thaum::Scrollbar.new(axis: :diagonal) }
  end

  # --- Options and layout ---

  def test_bars_for_maps_the_scrollbar_option_to_axes
    assert_empty Thaum::Scrollbar.bars_for(false, owner: "X")
    assert_equal [:vertical], Thaum::Scrollbar.bars_for(true, owner: "X").keys
    assert_equal %i[vertical horizontal], Thaum::Scrollbar.bars_for(:both, owner: "X").keys
  end

  def test_bars_for_rejects_an_axis_the_sigil_does_not_scroll_on
    error = assert_raises(ArgumentError) do
      Thaum::Scrollbar.bars_for(:horizontal, owner: "LogView", allowed: [:vertical])
    end
    assert_equal "LogView scrollbar: must be one of false, true, :vertical, got :horizontal", error.message
  end

  def test_layout_with_both_bars_leaves_the_corner_out
    content, bars = Thaum::Scrollbar.layout(area: Thaum::Rect.new(x: 0, y: 0, width: 5, height: 4),
                                            axes: %i[vertical horizontal])
    assert_equal Thaum::Rect.new(x: 0, y: 0, width: 4, height: 3), content
    assert_equal Thaum::Rect.new(x: 4, y: 0, width: 1, height: 3), bars[:vertical]
    assert_equal Thaum::Rect.new(x: 0, y: 3, width: 4, height: 1), bars[:horizontal]
  end

  def test_layout_places_bars_inside_an_offset_area
    _, bars = Thaum::Scrollbar.layout(area: Thaum::Rect.new(x: 1, y: 2, width: 5, height: 4), axes: [:vertical])
    assert_equal Thaum::Rect.new(x: 5, y: 2, width: 1, height: 4), bars[:vertical]
  end

  def test_layout_draws_no_bar_on_an_empty_area
    content, bars = Thaum::Scrollbar.layout(area: Thaum::Rect.new(x: 0, y: 0, width: 0, height: 4), axes: [:vertical])
    assert_equal 0, content.width
    assert_empty bars
  end

  # --- Clicking the track ---

  def test_a_press_below_the_thumb_pages_down
    extent = Extent.new(offset: 0, content: 40, viewport: 10)
    draw(extent: extent)
    assert_equal [true, [10]], feed(press(8), extent: extent)
  end

  def test_a_press_above_the_thumb_pages_up
    extent = Extent.new(offset: 30, content: 40, viewport: 10)
    draw(extent: extent)
    assert_equal [true, [20]], feed(press(0), extent: extent)
  end

  def test_paging_stops_at_the_ends
    extent = Extent.new(offset: 25, content: 40, viewport: 10) # thumb 6..8
    draw(extent: extent)
    assert_equal [true, [30]], feed(press(9), extent: extent)
  end

  def test_a_press_off_the_bar_is_not_taken
    extent = Extent.new(offset: 0, content: 40, viewport: 10)
    draw(extent: extent)
    assert_equal [false, []], feed(press(5, x: 1), extent: extent)
  end

  def test_a_press_with_another_button_is_not_taken
    extent = Extent.new(offset: 0, content: 40, viewport: 10)
    draw(extent: extent)
    assert_equal [false, []], feed(press(8, button: :right), extent: extent)
  end

  def test_a_press_on_a_bar_with_no_thumb_is_taken_and_scrolls_nothing
    extent = Extent.new(offset: 0, content: 4, viewport: 10)
    draw(extent: extent)
    assert_equal [true, []], feed(press(5), extent: extent)
  end

  def test_a_bar_never_drawn_takes_nothing
    assert_equal [false, []], feed(press(5), extent: Extent.new(offset: 0, content: 40, viewport: 10))
  end

  # The drag and release of a press the bar took stay with the bar, so the
  # Sigil doesn't start a selection from them.
  def test_the_drag_and_release_of_a_track_press_are_taken
    extent = Extent.new(offset: 0, content: 40, viewport: 10)
    draw(extent: extent)
    feed(press(8), extent: extent)
    assert_equal [true, []], feed(press(6, action: :drag), extent: extent)
    assert_equal [true, []], feed(press(6, action: :release), extent: extent)
    assert_equal [false, []], feed(press(6, action: :drag), extent: extent)
  end

  # --- Dragging the thumb ---

  def test_dragging_the_thumb_scrolls_in_proportion
    extent = Extent.new(offset: 0, content: 40, viewport: 10) # thumb 0..2, free 7, max 30
    draw(extent: extent)
    assert_equal [true, []], feed(press(1), extent: extent)
    assert_equal [true, [30]], feed(press(8, action: :drag), extent: extent)
  end

  # The cell grabbed stays under the pointer: grabbing the thumb's middle
  # and moving one cell moves the thumb one cell, not to the pointer.
  def test_the_grabbed_cell_stays_under_the_pointer
    extent = Extent.new(offset: 0, content: 40, viewport: 10)
    draw(extent: extent)
    feed(press(2), extent: extent) # bottom cell of the thumb 0..2
    _, offsets = feed(press(3, action: :drag), extent: extent)
    assert_equal [Thaum::Scrollbar.offset_at(start: 1, track: 10, length: 3, max_offset: 30)], offsets
  end

  # Under pointer capture a drag keeps coming after the pointer leaves the
  # bar, with coordinates past its edges: the thumb pins at the end.
  def test_a_drag_past_the_bar_pins_the_thumb_at_the_end
    extent = Extent.new(offset: 0, content: 40, viewport: 10)
    draw(extent: extent)
    feed(press(0), extent: extent)
    assert_equal [true, [30]], feed(press(25, x: -4, action: :drag), extent: extent)
    assert_equal [true, [0]], feed(press(-6, x: 9, action: :drag), extent: extent)
  end

  def test_release_ends_the_drag
    extent = Extent.new(offset: 0, content: 40, viewport: 10)
    draw(extent: extent)
    feed(press(0), extent: extent)
    assert_equal [true, []], feed(press(5, action: :release), extent: extent)
    assert_equal [false, []], feed(press(5, action: :drag), extent: extent)
  end

  def test_reset_forgets_a_held_drag
    extent = Extent.new(offset: 0, content: 40, viewport: 10)
    draw(extent: extent)
    feed(press(0), extent: extent)
    vbar.reset
    assert_equal [false, []], feed(press(5, action: :drag), extent: extent)
  end

  # On a one-cell track the thumb fills the track and has nowhere to go:
  # dragging it must leave the offset alone, not jump to the start.
  def test_a_drag_on_a_one_cell_track_scrolls_nothing
    extent = Extent.new(offset: 40, content: 100, viewport: 1)
    draw(extent: extent, rect: Thaum::Rect.new(x: 2, y: 0, width: 1, height: 1))
    assert_equal [true, []], feed(press(0), extent: extent)
    assert_equal [true, []], feed(press(3, action: :drag), extent: extent)
  end

  # Many offsets share one thumb position, so moving the pointer across
  # the bar, not along it, must not snap the view to that position's
  # offset: offset 1 of 990 would jump to 110.
  def test_a_drag_across_the_bar_scrolls_nothing
    extent = Extent.new(offset: 1, content: 1000, viewport: 10)
    draw(extent: extent)
    thumb = Thaum::Scrollbar.thumb(track: 10, offset: 1, content: 1000, viewport: 10)
    feed(press(thumb.start), extent: extent)
    assert_equal [true, []], feed(press(thumb.start, x: 7, action: :drag), extent: extent)
  end

  # A bar whose strip no longer fits is not drawn, and must stop taking
  # presses where it was drawn before.
  def test_a_bar_left_out_of_the_layout_takes_nothing
    bars = { vertical: vbar }
    extent = Extent.new(offset: 0, content: 40, viewport: 10)
    Thaum::Scrollbar.render_bars(bars, canvas: canvas, theme: theme) { extent }
    assert feed(press(8), extent: extent).first
    vbar.reset
    Thaum::Scrollbar.render_bars(bars, canvas: canvas, theme: theme,
                                       area: Thaum::Rect.new(x: 0, y: 0, width: 0, height: 10)) { extent }
    assert_equal [false, []], feed(press(8), extent: extent)
  end

  def test_a_horizontal_drag_follows_x
    hbar = Thaum::Scrollbar.new(axis: :horizontal)
    canvas_rect = Thaum::Rect.new(x: 0, y: 9, width: 3, height: 1)
    extent = Extent.new(offset: 0, content: 9, viewport: 3) # track 3, thumb 1, free 2, max 6
    draw(hbar, rect: canvas_rect, extent: extent)
    assert_equal true, feed(press(9, x: 0), extent: extent, bar: hbar).first
    assert_equal [true, [6]], feed(press(9, x: 2, action: :drag), extent: extent, bar: hbar)
  end
end
