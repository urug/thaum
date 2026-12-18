# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require "thaum/minitest"

class TestPanel < Minitest::Test
  # An App that lays out whatever partition block it is given.
  class Host
    include Thaum::App

    def initialize(&layout)
      @layout = layout
    end

    def partition = instance_exec(&@layout)
  end

  def text(content) = Thaum::Text.new(content: content)

  def run_host(layout, cols:, rows:, &)
    Thaum::Test::Harness.run(Host.new(&layout), cols: cols, rows: rows, &)
  end

  def fill(node) = proc { vertical { region(height: :fill) { node } } }

  def setup
    Thaum::Test.reset_deprecation_warnings
  end

  def panel_rows(**)
    panel = Thaum::Panel.new(child: text(""), title: "T", **)
    run_host(fill(panel), cols: 6, rows: 3) { |h| return rows_of(h) }
  end

  def rows_of(h) = h.text.split("\n")

  # ----- Border, title, child -------------------------------------------

  def test_draws_a_light_border_around_its_child
    panel = Thaum::Panel.new(child: text("hi"))
    run_host(fill(panel), cols: 6, rows: 3) do |h|
      assert_equal ["┌────┐", "│hi  │", "└────┘"], rows_of(h)
    end
  end

  def test_title_sits_in_the_top_edge
    panel = Thaum::Panel.new(child: text("body"), title: "Box")
    run_host(fill(panel), cols: 12, rows: 4) do |h|
      assert_snapshot(actual: h.text, name: "panel/titled")
      assert_equal "┌ Box ─────┐", rows_of(h).first
    end
  end

  def test_long_title_is_clipped_inside_the_corners
    panel = Thaum::Panel.new(child: text(""), title: "A very long title indeed")
    run_host(fill(panel), cols: 10, rows: 3) do |h|
      top = rows_of(h).first
      assert_equal "┌", top[0]
      assert_equal "┐", top[-1]
      assert_equal 10, top.length
    end
  end

  def test_wide_title_never_overwrites_the_right_corner
    panel = Thaum::Panel.new(child: text(""), title: "漢字漢字漢字")
    run_host(fill(panel), cols: 8, rows: 3) do |h|
      assert_equal "┐", h.buffer.cell(x: 7, y: 0).char
    end
  end

  def test_title_control_characters_are_sanitized
    panel = Thaum::Panel.new(child: text(""), title: "a\e[31mb")
    run_host(fill(panel), cols: 16, rows: 3) do |h|
      refute_includes h.text, "\e"
    end
  end

  # Buffer#set merges box glyphs, so a title's box characters would
  # combine with the edge beneath them (│ over ─ reads ┼).
  def test_box_drawing_characters_in_a_title_draw_literally
    panel = Thaum::Panel.new(child: text(""), title: "│═")
    run_host(fill(panel), cols: 10, rows: 3) do |h|
      assert_equal "┌ │═ ────┐", rows_of(h).first
    end
  end

  def test_styles_choose_the_glyph_family
    { light: "┌", heavy: "┏", double: "╔", rounded: "╭" }.each do |style, corner|
      panel = Thaum::Panel.new(child: text(""), style: style)
      run_host(fill(panel), cols: 4, rows: 3) do |h|
        assert_equal corner, h.buffer.cell(x: 0, y: 0).char, "style #{style}"
      end
    end
  end

  # Their edge glyphs are not box-drawing segments, so a seam's tee arm
  # would overwrite the corner instead of merging into it.
  def test_styles_that_cannot_join_raise
    %i[dashed dotted ascii bogus].each do |style|
      error = assert_raises(ArgumentError) { Thaum::Panel.new(child: text(""), style: style) }
      assert_equal "unknown style #{style.inspect} (use :light, :heavy, :double, :rounded)", error.message
    end
  end

  # nil means "not given" (so options can be forwarded); false is a value.
  def test_false_style_raises_instead_of_meaning_light
    error = assert_raises(ArgumentError) { Thaum::Panel.new(child: text(""), style: false) }
    assert_match(/unknown style false/, error.message)
  end

  def test_style_reader
    assert_equal :heavy, Thaum::Panel.new(child: text(""), style: :heavy).style
    assert_equal :light, Thaum::Panel.new(child: text("")).style
  end

  # ----- weight: (0.3 spelling of style:, removed at 1.0) ---------------

  def test_deprecated_weight_draws_like_style
    %i[light heavy double].each do |name|
      capture_io { assert_equal panel_rows(style: name), panel_rows(weight: name), "weight #{name}" }
    end
  end

  def test_deprecated_weight_warns_once
    _, first = capture_io { Thaum::Panel.new(child: text(""), weight: :heavy) }
    _, again = capture_io { Thaum::Panel.new(child: text(""), weight: :double) }
    assert_match(/Panel weight: is deprecated.*style:/, first)
    assert_empty again
  end

  def test_deprecated_weight_reader_returns_the_style_and_warns_once
    panel = Thaum::Panel.new(child: text(""), style: :double)
    _, first = capture_io { assert_equal :double, panel.weight }
    _, again = capture_io { assert_equal :double, panel.weight }
    assert_match(/Panel#weight is deprecated.*#style/, first)
    assert_empty again
  end

  def test_weight_and_style_together_raise
    error = assert_raises(ArgumentError) { Thaum::Panel.new(child: text(""), weight: :heavy, style: :heavy) }
    assert_match(/weight:.*style:/, error.message)
  end

  def test_unknown_weight_raises
    capture_io do
      error = assert_raises(ArgumentError) { Thaum::Panel.new(child: text(""), weight: :bogus) }
      assert_match(/unknown style :bogus/, error.message)
    end
  end

  def test_padding_insets_the_child_inside_the_border
    child = text("x")
    panel = Thaum::Panel.new(child: child, padding: 1)
    run_host(fill(panel), cols: 10, rows: 6) do |_h|
      assert_equal Thaum::Rect.new(x: 2, y: 2, width: 6, height: 2), child.rect
    end
  end

  def test_negative_padding_raises
    assert_raises(ArgumentError) { Thaum::Panel.new(child: text(""), padding: -1) }
  end

  def test_tiny_panel_renders_without_error
    panel = Thaum::Panel.new(child: text("x"), title: "T", padding: 2)
    run_host(fill(panel), cols: 1, rows: 1) do |h|
      assert_equal 1, h.text.length
    end
  end

  def test_wraps_a_layout_child
    a = text("a")
    b = text("b")
    inner = Class.new do
      include Thaum::Layout

      define_method(:partition) do
        horizontal do
          region(width: 1) { a }
          region(width: :fill) { b }
        end
      end
    end.new
    panel = Thaum::Panel.new(child: inner)
    run_host(fill(panel), cols: 5, rows: 3) do |h|
      assert_equal "│ab │", rows_of(h)[1]
    end
  end

  # ----- Junctions ------------------------------------------------------

  def test_side_by_side_panels_joined_on_the_left_share_a_column
    left  = Thaum::Panel.new(child: text("a"), join: :right)
    right = Thaum::Panel.new(child: text("b"), join: :left)
    layout = proc do
      horizontal do
        region(width: 4)     { left }
        region(width: :fill) { right }
      end
    end
    run_host(layout, cols: 7, rows: 3) do |h|
      assert_equal ["┌──┬──┐", "│a │b │", "└──┴──┘"], rows_of(h)
    end
  end

  def test_stacked_panels_joined_on_the_top_share_a_row
    upper = Thaum::Panel.new(child: text("a"), join: :bottom)
    lower = Thaum::Panel.new(child: text("b"), join: :top)
    layout = proc do
      vertical do
        region(height: 2)     { upper }
        region(height: :fill) { lower }
      end
    end
    run_host(layout, cols: 4, rows: 5) do |h|
      assert_equal ["┌──┐", "│a │", "├──┤", "│b │", "└──┘"], rows_of(h)
    end
  end

  def test_the_lower_panels_title_sits_on_the_shared_row
    upper = Thaum::Panel.new(child: text("a"), title: "Up", join: :bottom)
    lower = Thaum::Panel.new(child: text("b"), title: "Down", join: :top)
    layout = proc do
      vertical do
        region(height: 2)     { upper }
        region(height: :fill) { lower }
      end
    end
    run_host(layout, cols: 10, rows: 5) do |h|
      assert_equal ["┌ Up ────┐", "│a       │", "├ Down ──┤"], rows_of(h).first(3)
    end
  end

  def test_four_panels_meet_in_a_cross
    tl = Thaum::Panel.new(child: text("1"), join: %i[right bottom])
    tr = Thaum::Panel.new(child: text("2"), join: %i[left bottom])
    bl = Thaum::Panel.new(child: text("3"), join: %i[top right])
    br = Thaum::Panel.new(child: text("4"), join: %i[left top])
    layout = proc do
      vertical do
        region(height: 2) do
          horizontal do
            region(width: 4)     { tl }
            region(width: :fill) { tr }
          end
        end
        region(height: :fill) do
          horizontal do
            region(width: 4)     { bl }
            region(width: :fill) { br }
          end
        end
      end
    end
    run_host(layout, cols: 7, rows: 5) do |h|
      assert_snapshot(actual: h.text, name: "panel/grid")
      assert_equal ["┌──┬──┐", "│1 │2 │", "├──┼──┤", "│3 │4 │", "└──┴──┘"], rows_of(h)
    end
  end

  # ----- Seams that end mid-edge ------------------------------------------

  # Panels above a seam row, each opting in with join: :bottom, then one
  # region below holding `lower`.
  def stacked_over(lower, uppers, upper_height: 2)
    proc do
      vertical do
        region(height: upper_height) do
          horizontal do
            uppers.each { |width, panel| region(width: width) { panel } }
          end
        end
        region(height: :fill) { lower }
      end
    end
  end

  def test_two_panels_over_one_put_a_tee_in_the_lower_panels_top_edge
    left  = Thaum::Panel.new(child: text("a"), join: %i[right bottom])
    right = Thaum::Panel.new(child: text("b"), join: %i[left bottom])
    lower = Thaum::Panel.new(child: text("c"), join: :top)
    run_host(stacked_over(lower, [[4, left], [:fill, right]]), cols: 7, rows: 5) do |h|
      assert_snapshot(actual: h.text, name: "panel/two_over_one")
      assert_equal ["┌──┬──┐", "│a │b │", "├──┴──┤", "│c    │", "└─────┘"], rows_of(h)
    end
  end

  def test_one_panel_over_two_ends_the_seam_in_a_down_tee
    upper = Thaum::Panel.new(child: text("a"), join: :bottom)
    left  = Thaum::Panel.new(child: text("b"), join: %i[top right])
    right = Thaum::Panel.new(child: text("c"), join: %i[top left])
    layout = proc do
      vertical do
        region(height: 2) { upper }
        region(height: :fill) do
          horizontal do
            region(width: 4)     { left }
            region(width: :fill) { right }
          end
        end
      end
    end
    run_host(layout, cols: 7, rows: 5) do |h|
      assert_snapshot(actual: h.text, name: "panel/one_over_two")
      assert_equal ["┌─────┐", "│a    │", "├──┬──┤", "│b │c │", "└──┴──┘"], rows_of(h)
    end
  end

  def test_three_panels_over_one_put_two_tees_in_the_lower_panels_top_edge
    uppers = [
      [4,     Thaum::Panel.new(child: text("a"), join: %i[right bottom])],
      [3,     Thaum::Panel.new(child: text("b"), join: %i[left right bottom])],
      [:fill, Thaum::Panel.new(child: text("c"), join: %i[left bottom])]
    ]
    lower = Thaum::Panel.new(child: text("d"), join: :top)
    run_host(stacked_over(lower, uppers), cols: 10, rows: 5) do |h|
      assert_snapshot(actual: h.text, name: "panel/three_over_one")
      assert_equal ["┌──┬──┬──┐", "│a │b │c │", "├──┴──┴──┤", "│d       │", "└────────┘"], rows_of(h)
    end
  end

  def test_one_panel_beside_two_puts_a_tee_in_the_left_panels_right_edge
    left  = Thaum::Panel.new(child: text("a"), join: :right)
    upper = Thaum::Panel.new(child: text("b"), join: %i[left bottom])
    lower = Thaum::Panel.new(child: text("c"), join: %i[left top])
    layout = proc do
      horizontal do
        region(width: 4) { left }
        region(width: :fill) do
          vertical do
            region(height: 2)     { upper }
            region(height: :fill) { lower }
          end
        end
      end
    end
    run_host(layout, cols: 7, rows: 5) do |h|
      assert_snapshot(actual: h.text, name: "panel/one_beside_two")
      assert_equal ["┌──┬──┐", "│a │b │", "│  ├──┤", "│  │c │", "└──┴──┘"], rows_of(h)
    end
  end

  def test_a_mid_edge_tee_follows_the_seam_when_the_terminal_resizes
    left  = Thaum::Panel.new(child: text(""), join: %i[right bottom])
    right = Thaum::Panel.new(child: text(""), join: %i[left bottom])
    lower = Thaum::Panel.new(child: text(""), join: :top)
    run_host(stacked_over(lower, [[:fill, left], [:fill, right]]), cols: 8, rows: 5) do |h|
      assert_equal "├──┴───┤", rows_of(h)[2]
      h.resize(12, 5)
      assert_equal "├────┴─────┤", rows_of(h)[2]
    end
  end

  def test_mid_edge_tees_take_the_panels_style
    { heavy: "┣━━┻━━┫", double: "╠══╩══╣", rounded: "├──┴──┤" }.each do |style, row|
      left  = Thaum::Panel.new(child: text(""), style: style, join: %i[right bottom])
      right = Thaum::Panel.new(child: text(""), style: style, join: %i[left bottom])
      lower = Thaum::Panel.new(child: text(""), style: style, join: :top)
      run_host(stacked_over(lower, [[4, left], [:fill, right]]), cols: 7, rows: 5) do |h|
        assert_equal row, rows_of(h)[2], "style #{style}"
      end
    end
  end

  # The upper-right Panel draws its own bottom edge (no join: :bottom), so
  # its right line ends in its own ┘ and doesn't continue into the corner below.
  def test_a_neighbor_that_does_not_join_back_adds_no_arm
    left  = Thaum::Panel.new(child: text(""), join: %i[right bottom])
    right = Thaum::Panel.new(child: text(""), join: :left)
    lower = Thaum::Panel.new(child: text(""), join: :top)
    err = capture_io do
      run_host(stacked_over(lower, [[4, left], [:fill, right]], upper_height: 3), cols: 7, rows: 6) do |h|
        assert_equal "├──┴──┐", rows_of(h)[3]
      end
    end.last
    assert_match(/join: :top, but the Panel above it \(Thaum::Panel\) has no join: :bottom/, err)
  end

  # Only the tier directly above counts: the top tier's seam stops at the
  # middle Panel and must not reappear in the bottom one.
  def test_only_an_abutting_panel_adds_an_arm
    left   = Thaum::Panel.new(child: text(""), join: %i[right bottom])
    right  = Thaum::Panel.new(child: text(""), join: %i[left bottom])
    middle = Thaum::Panel.new(child: text(""), join: %i[top bottom])
    bottom = Thaum::Panel.new(child: text(""), join: :top)
    layout = proc do
      vertical do
        region(height: 2) do
          horizontal do
            region(width: 4)     { left }
            region(width: :fill) { right }
          end
        end
        region(height: 2)     { middle }
        region(height: :fill) { bottom }
      end
    end
    run_host(layout, cols: 7, rows: 7) do |h|
      assert_equal ["├──┴──┤", "│     │", "├─────┤"], rows_of(h)[2, 3]
    end
  end

  def test_neighbors_are_the_joined_panels_that_touch_and_overlap_a_side
    tl = Thaum::Panel.new(child: text(""), join: %i[right bottom])
    tr = Thaum::Panel.new(child: text(""), join: %i[left bottom])
    bl = Thaum::Panel.new(child: text(""), join: %i[top right])
    br = Thaum::Panel.new(child: text(""), join: %i[left top])
    layout = proc do
      vertical do
        region(height: 2) do
          horizontal do
            region(width: 4)     { tl }
            region(width: :fill) { tr }
          end
        end
        region(height: :fill) do
          horizontal do
            region(width: 4)     { bl }
            region(width: :fill) { br }
          end
        end
      end
    end
    run_host(layout, cols: 7, rows: 5) do |_h|
      assert_equal [bl], tl.neighbors(:bottom)
      assert_equal [tr], tl.neighbors(:right)
      assert_equal [tl], bl.neighbors(:top)
      assert_equal [bl], br.neighbors(:left)
      assert_empty tl.neighbors(:top)
    end
  end

  def test_abutting_includes_panels_that_do_not_join_back
    left  = Thaum::Panel.new(child: text(""), join: %i[right bottom])
    right = Thaum::Panel.new(child: text(""), join: :left)
    lower = Thaum::Panel.new(child: text(""), join: :top)
    capture_io do
      run_host(stacked_over(lower, [[4, left], [:fill, right]], upper_height: 3), cols: 7, rows: 6) do |_h|
        assert_equal [left, right], lower.abutting(:top)
        assert_equal [left], lower.neighbors(:top)
      end
    end
  end

  # A zero-width rect touches its own left side; it isn't its own neighbor.
  # render draws no border below 2x2, so such a Panel has no lines to
  # continue: the one-column Panel in the middle adds no ┴ below it.
  def test_a_panel_too_small_for_a_border_adds_no_arm
    uppers = [
      [4,     Thaum::Panel.new(child: text(""), join: %i[right bottom])],
      [1,     Thaum::Panel.new(child: text(""), join: %i[left right bottom])],
      [:fill, Thaum::Panel.new(child: text(""), join: %i[left bottom])]
    ]
    lower = Thaum::Panel.new(child: text(""), join: :top)
    run_host(stacked_over(lower, uppers), cols: 10, rows: 5) do |h|
      assert_equal "├──┴─────┤", rows_of(h)[2]
    end
  end

  # The same for a one-row Panel in a stack beside a tall one: no ├ on
  # the tall Panel's right edge at that row.
  def test_a_panel_too_short_for_a_border_adds_no_arm
    tall  = Thaum::Panel.new(child: text(""), join: :right)
    upper = Thaum::Panel.new(child: text(""), join: %i[left bottom])
    thin  = Thaum::Panel.new(child: text(""), join: %i[left top bottom])
    lower = Thaum::Panel.new(child: text(""), join: %i[left top])
    layout = proc do
      horizontal do
        region(width: 4) { tall }
        region(width: :fill) do
          vertical do
            region(height: 2)     { upper }
            region(height: 1)     { thin }
            region(height: :fill) { lower }
          end
        end
      end
    end
    run_host(layout, cols: 7, rows: 7) do |h|
      assert_equal "┬││├││┴", rows_of(h).map { |row| row[3] }.join
    end
  end

  # A zero-width Panel touches the row above the lower Panel but shares
  # none of its length.
  def test_a_zero_width_panel_does_not_abut_the_panel_below
    left     = Thaum::Panel.new(child: text(""), join: %i[right bottom])
    squeezed = Thaum::Panel.new(child: text(""), join: %i[left right bottom])
    right    = Thaum::Panel.new(child: text(""), join: %i[left bottom])
    lower    = Thaum::Panel.new(child: text(""), join: :top)
    run_host(stacked_over(lower, [[4, left], [0, squeezed], [:fill, right]]), cols: 7, rows: 5) do |_h|
      assert_equal 0, squeezed.rect.width
      assert_equal [left, right].map(&:object_id), lower.abutting(:top).map(&:object_id)
    end
  end

  def test_a_collapsed_panel_does_not_abut_itself
    squeezed = Thaum::Panel.new(child: text(""), join: %i[left right])
    filler   = text("")
    layout = proc do
      horizontal do
        region(width: 0)     { squeezed }
        region(width: :fill) { filler }
      end
    end
    run_host(layout, cols: 5, rows: 3) do |_h|
      assert_equal 0, squeezed.rect.width
      assert_empty squeezed.abutting(:left)
    end
  end

  def test_an_unmounted_panel_has_no_neighbors
    assert_empty Thaum::Panel.new(child: text(""), join: :top).neighbors(:top)
  end

  # With no neighbors to continue them, joined corners stay plain.
  def test_an_unmounted_joined_panel_draws_plain_corners
    buffer = Thaum::Rendering::Buffer.new(width: 4, height: 3)
    canvas = Thaum::Rendering::Canvas.new(buffer: buffer, rect: Thaum::Rect.new(x: 0, y: 0, width: 4, height: 3))
    Thaum::Panel.new(child: text(""), join: %i[top right]).render(canvas: canvas, theme: Thaum::Themes::DEFAULT)
    assert_equal "┌──┐", buffer.to_text_snapshot.split("\n").first
  end

  # A modal is an overlay, not part of the layout tree, so it never adds a
  # neighbor. (A Panel can't be shown as a modal: show_modal needs rect=.)
  def test_an_open_modal_adds_no_neighbors
    left  = Thaum::Panel.new(child: text(""), join: %i[right bottom])
    right = Thaum::Panel.new(child: text(""), join: %i[left bottom])
    lower = Thaum::Panel.new(child: text(""), join: :top)
    run_host(stacked_over(lower, [[4, left], [:fill, right]]), cols: 7, rows: 5) do |h|
      h.app.show_modal(sigil: text(""), width: 7, height: 2, x: 0, y: 0)
      h.tick
      assert_equal [left, right], lower.neighbors(:top)
      assert_equal "├──┴──┤", rows_of(h)[2]
    end
  end

  # Neighbors come from the App's live tree: a Panel that repartition
  # removed keeps its old rect, and it must not leave a tee behind.
  def test_a_removed_panel_no_longer_adds_a_tee
    left  = Thaum::Panel.new(child: text(""), join: %i[right bottom])
    right = Thaum::Panel.new(child: text(""), join: %i[left bottom])
    whole = Thaum::Panel.new(child: text(""), join: :bottom)
    lower = Thaum::Panel.new(child: text(""), join: :top)
    split = true
    layout = proc do
      vertical do
        region(height: 2) do
          if split
            horizontal do
              region(width: 4)     { left }
              region(width: :fill) { right }
            end
          else
            whole
          end
        end
        region(height: :fill) { lower }
      end
    end
    run_host(layout, cols: 7, rows: 5) do |h|
      assert_equal "├──┴──┤", rows_of(h)[2]
      split = false
      h.app.repartition
      h.app.request_render
      h.tick
      refute_nil left.rect
      assert_equal "├─────┤", rows_of(h)[2]
    end
  end

  # A seam only counts where both sides opted in: a Panel above that draws
  # its own bottom edge is not continued into the lower Panel's top edge.
  def test_a_panel_above_that_does_not_join_adds_no_tee
    left  = Thaum::Panel.new(child: text("a"), join: :right)
    right = Thaum::Panel.new(child: text("b"), join: :left)
    lower = Thaum::Panel.new(child: text("c"))
    run_host(stacked_over(lower, [[4, left], [:fill, right]], upper_height: 3), cols: 7, rows: 6) do |h|
      assert_equal "┌─────┐", rows_of(h)[3]
    end
  end

  # Rounded corners have no tee form: the seam's corners square off
  # (╮ + ─ → ┬) and the outer corners stay round.
  def test_seams_get_tees_of_their_own_style
    {
      heavy: ["┏━━┳━━┓", "┗━━┻━━┛"], double: ["╔══╦══╗", "╚══╩══╝"], rounded: ["╭──┬──╮", "╰──┴──╯"]
    }.each do |style, (top, bottom)|
      left  = Thaum::Panel.new(child: text(""), style: style, join: :right)
      right = Thaum::Panel.new(child: text(""), style: style, join: :left)
      layout = proc do
        horizontal do
          region(width: 4)     { left }
          region(width: :fill) { right }
        end
      end
      run_host(layout, cols: 7, rows: 3) do |h|
        assert_equal [top, bottom], [rows_of(h).first, rows_of(h).last], "style #{style}"
      end
    end
  end

  # ----- Mixed-style seams ----------------------------------------------
  #
  # The Panel that draws a seam draws the arms its neighbors' lines add in
  # the neighbors' style. Unicode has no heavy+double glyphs, so a heavy
  # segment there is drawn light; where an axis would still mix light and
  # double there is no glyph at all, and the tee keeps the drawing
  # Panel's own style.

  def side_by_side(left, right)
    proc do
      horizontal do
        region(width: 4)     { left }
        region(width: :fill) { right }
      end
    end
  end

  # Left draws the seam; the east arms take the right Panel's style.
  def test_a_vertical_seam_between_styles_takes_the_right_panels_arms
    {
      %i[light heavy]   => ["┌──┮━━┓", "└──┶━━┛"],
      %i[light double]  => ["┌──┬══╗", "└──┴══╝"],
      %i[heavy light]   => ["┏━━┱──┐", "┗━━┹──┘"],
      %i[heavy double]  => ["┏━━┳══╗", "┗━━┻══╝"],
      %i[double light]  => ["╔══╦──┐", "╚══╩──┘"],
      %i[double heavy]  => ["╔══╦━━┓", "╚══╩━━┛"]
    }.each do |(mine, theirs), (top, bottom)|
      left  = Thaum::Panel.new(child: text(""), style: mine, join: :right)
      right = Thaum::Panel.new(child: text(""), style: theirs, join: :left)
      run_host(side_by_side(left, right), cols: 7, rows: 3) do |h|
        assert_equal [top, bottom], [rows_of(h).first, rows_of(h).last], "#{mine} | #{theirs}"
      end
    end
  end

  # The lower Panel draws the seam, its corners and its mid-edge tee; the
  # up arms take the upper Panels' style.
  def test_a_horizontal_seam_between_styles_takes_the_upper_panels_arms
    {
      %i[heavy light]   => "┞──┸──┦",
      %i[double light]  => "├──╨──┤",
      %i[light heavy]   => "┢━━┷━━┪",
      %i[double heavy]  => "┣━━╨━━┫",
      %i[light double]  => "╠══╧══╣",
      %i[heavy double]  => "╠══╧══╣"
    }.each do |(upper, lower_style), row|
      left  = Thaum::Panel.new(child: text(""), style: upper, join: %i[right bottom])
      right = Thaum::Panel.new(child: text(""), style: upper, join: %i[left bottom])
      lower = Thaum::Panel.new(child: text(""), style: lower_style, join: :top)
      run_host(stacked_over(lower, [[4, left], [:fill, right]]), cols: 7, rows: 5) do |h|
        assert_equal row, rows_of(h)[2], "#{upper} over #{lower_style}"
      end
    end
  end

  def test_a_mid_edge_tee_on_a_vertical_seam_takes_the_neighbors_arm
    { heavy: "│  ┝━━┫", double: "│  ╞══╣" }.each do |theirs, row|
      left  = Thaum::Panel.new(child: text(""), join: :right)
      upper = Thaum::Panel.new(child: text(""), style: theirs, join: %i[left bottom])
      lower = Thaum::Panel.new(child: text(""), style: theirs, join: %i[left top])
      layout = proc do
        horizontal do
          region(width: 4) { left }
          region(width: :fill) do
            vertical do
              region(height: 2)     { upper }
              region(height: :fill) { lower }
            end
          end
        end
      end
      run_host(layout, cols: 7, rows: 5) do |h|
        assert_equal row, rows_of(h)[2], "light | #{theirs}"
      end
    end
  end

  def test_a_mixed_style_seam_is_accented_when_the_neighbor_has_focus
    box   = Thaum::Checkbox.new(label: "b")
    left  = Thaum::Panel.new(child: text("a"), join: :right)
    right = Thaum::Panel.new(child: box, style: :heavy, join: :left)
    run_host(side_by_side(left, right), cols: 9, rows: 3) do |h|
      theme = h.app.theme
      assert_same box, h.focused
      assert_equal(%w[┮ │ ┶], (0..2).map { |y| h.buffer.cell(x: 3, y: y).char })
      3.times do |y|
        style = h.buffer.cell(x: 3, y: y).style
        assert_equal [theme.accent, true], [style.fg, style.highlight], "seam cell (3, #{y})"
      end
      corner = h.buffer.cell(x: 0, y: 0).style
      assert_equal [theme.border, false], [corner.fg, corner.highlight]
    end
  end

  def test_a_panel_never_draws_outside_its_rect
    buffer = Thaum::Rendering::Buffer.new(width: 9, height: 5)
    rect   = Thaum::Rect.new(x: 2, y: 1, width: 5, height: 3)
    canvas = Thaum::Rendering::Canvas.new(buffer: buffer, rect: rect)
    panel  = Thaum::Panel.new(child: text(""), title: "a very long title", join: %i[left top right bottom])
    panel.render(canvas: canvas, theme: Thaum::Themes::DEFAULT)

    5.times do |y|
      9.times do |x|
        next if x.between?(2, 6) && y.between?(1, 3)

        assert_equal " ", buffer.cell(x: x, y: y).char, "cell (#{x}, #{y})"
      end
    end
  end

  def test_a_panel_paints_its_whole_rect
    buffer = Thaum::Rendering::Buffer.new(width: 5, height: 3)
    buffer.set(x: 0, y: 1, char: "│")
    canvas = Thaum::Rendering::Canvas.new(buffer: buffer, rect: Thaum::Rect.new(x: 0, y: 0, width: 5, height: 3))
    Thaum::Panel.new(child: text(""), join: :left).render(canvas: canvas, theme: Thaum::Themes::DEFAULT)

    assert_equal " ", buffer.cell(x: 0, y: 1).char
  end

  def test_joined_child_starts_right_after_the_neighbors_edge
    child = text("b")
    left  = Thaum::Panel.new(child: text("a"), join: :right)
    right = Thaum::Panel.new(child: child, join: :left)
    layout = proc do
      horizontal do
        region(width: 4)     { left }
        region(width: :fill) { right }
      end
    end
    run_host(layout, cols: 7, rows: 3) do |_h|
      assert_equal Thaum::Rect.new(x: 4, y: 1, width: 2, height: 1), child.rect
    end
  end

  def test_unknown_join_side_raises
    assert_raises(ArgumentError) { Thaum::Panel.new(child: text(""), join: :middle) }
  end

  # ----- Focus ----------------------------------------------------------

  def test_border_is_accented_and_highlighted_while_a_descendant_has_focus
    box   = Thaum::Checkbox.new(label: "ok")
    panel = Thaum::Panel.new(child: box, title: "T")
    run_host(fill(panel), cols: 10, rows: 3) do |h|
      theme = h.app.theme
      assert_same box, h.focused
      corner = h.buffer.cell(x: 0, y: 0).style
      assert_equal theme.accent, corner.fg
      assert corner.highlight
      assert_equal theme.accent, h.buffer.cell(x: 2, y: 0).style.fg # title
    end
  end

  def test_border_is_plain_without_focus_inside
    plain = Thaum::Panel.new(child: text("x"))
    box   = Thaum::Checkbox.new(label: "ok")
    layout = proc do
      vertical do
        region(height: 3)     { plain }
        region(height: :fill) { box }
      end
    end
    run_host(layout, cols: 10, rows: 4) do |h|
      theme = h.app.theme
      assert_same box, h.focused
      corner = h.buffer.cell(x: 0, y: 0).style
      assert_equal theme.border, corner.fg
      refute corner.highlight
    end
  end

  # The left Panel draws a vertical seam, so it accents the seam column
  # when the Panel on its right has focus; its own edges stay plain.
  def test_a_vertical_seam_is_accented_when_the_right_panel_has_focus
    box   = Thaum::Checkbox.new(label: "b")
    left  = Thaum::Panel.new(child: text("a"), join: :right)
    right = Thaum::Panel.new(child: box, join: :left)
    layout = proc do
      horizontal do
        region(width: 4)     { left }
        region(width: :fill) { right }
      end
    end
    run_host(layout, cols: 9, rows: 3) do |h|
      theme = h.app.theme
      assert_same box, h.focused
      3.times do |y|
        style = h.buffer.cell(x: 3, y: y).style
        assert_equal [theme.accent, true], [style.fg, style.highlight], "seam cell (3, #{y})"
      end
      corner = h.buffer.cell(x: 0, y: 0).style
      assert_equal [theme.border, false], [corner.fg, corner.highlight]
    end
  end

  # The lower Panel draws a horizontal seam, so it accents the seam row
  # when the Panel above has focus; its title stays its own.
  def test_a_horizontal_seam_is_accented_when_the_upper_panel_has_focus
    box   = Thaum::Checkbox.new(label: "a")
    upper = Thaum::Panel.new(child: box, join: :bottom)
    lower = Thaum::Panel.new(child: text("b"), title: "Lo", join: :top)
    layout = proc do
      vertical do
        region(height: 2)     { upper }
        region(height: :fill) { lower }
      end
    end
    run_host(layout, cols: 10, rows: 5) do |h|
      theme = h.app.theme
      assert_same box, h.focused
      [0, 5, 9].each do |x|
        style = h.buffer.cell(x: x, y: 2).style
        assert_equal [theme.accent, true], [style.fg, style.highlight], "seam cell (#{x}, 2)"
      end
      title = h.buffer.cell(x: 2, y: 2).style
      assert_equal [theme.fg, false], [title.fg, title.highlight]
      corner = h.buffer.cell(x: 0, y: 4).style
      assert_equal [theme.border, false], [corner.fg, corner.highlight]
    end
  end

  # In a cross, the center ┼ and the seam arms on the focused Panel's
  # outline are accented; seam cells off that outline are not.
  def test_only_the_focused_panels_part_of_a_seam_is_accented
    box = Thaum::Checkbox.new(label: "2")
    tl = Thaum::Panel.new(child: text("1"), join: %i[right bottom])
    tr = Thaum::Panel.new(child: box, join: %i[left bottom])
    bl = Thaum::Panel.new(child: text("3"), join: %i[top right])
    br = Thaum::Panel.new(child: text("4"), join: %i[left top])
    layout = proc do
      vertical do
        region(height: 2) do
          horizontal do
            region(width: 4)     { tl }
            region(width: :fill) { tr }
          end
        end
        region(height: :fill) do
          horizontal do
            region(width: 4)     { bl }
            region(width: :fill) { br }
          end
        end
      end
    end
    run_host(layout, cols: 9, rows: 5) do |h|
      theme = h.app.theme
      lit   = ->(x, y) { h.buffer.cell(x: x, y: y).style.fg == theme.accent }
      assert_same box, h.focused
      assert [[3, 0], [3, 1], [3, 2], [5, 2], [8, 2]].all? { |x, y| lit.call(x, y) }, "tr's outline"
      refute [[0, 2], [2, 2], [3, 3], [3, 4]].any? { |x, y| lit.call(x, y) }, "off tr's outline"
    end
  end

  # A Panel below 2x2 draws no border, so it has no outline to continue:
  # focus inside it leaves its neighbor's edge plain.
  def test_a_panel_too_small_for_a_border_accents_no_seam
    box   = Thaum::Checkbox.new(label: "b")
    left  = Thaum::Panel.new(child: text("a"), join: :right)
    right = Thaum::Panel.new(child: box, join: :left)
    layout = proc do
      horizontal do
        region(width: 4)     { left }
        region(width: :fill) { right }
      end
    end
    run_host(layout, cols: 5, rows: 3) do |h|
      theme = h.app.theme
      assert_same box, h.focused
      3.times do |y|
        assert_equal theme.border, h.buffer.cell(x: 3, y: y).style.fg, "edge cell (3, #{y})"
      end
    end
  end

  # Off the grid, the lower Panel's mid-edge ┴ is on the focused upper
  # Panel's outline, and the rest of the lower Panel's top edge is not.
  def test_a_mid_edge_tee_is_accented_on_the_focused_panels_outline
    box   = Thaum::Checkbox.new(label: "b")
    left  = Thaum::Panel.new(child: text("a"), join: %i[right bottom])
    right = Thaum::Panel.new(child: box, join: %i[left bottom])
    lower = Thaum::Panel.new(child: text("c"), join: :top)
    run_host(stacked_over(lower, [[4, left], [:fill, right]]), cols: 9, rows: 5) do |h|
      theme = h.app.theme
      lit   = ->(x, y) { h.buffer.cell(x: x, y: y).style.fg == theme.accent }
      assert_same box, h.focused
      assert_equal "┴", h.buffer.cell(x: 3, y: 2).char
      assert [[3, 0], [3, 1], [3, 2], [5, 2], [8, 2]].all? { |x, y| lit.call(x, y) }, "right's outline"
      refute [[0, 2], [2, 2], [0, 4]].any? { |x, y| lit.call(x, y) }, "off right's outline"
    end
  end

  # One Panel over two: the ┬ that ends the lower seam is on the upper
  # Panel's outline; the seam below it is not.
  def test_a_down_tee_is_accented_when_the_panel_above_has_focus
    box   = Thaum::Checkbox.new(label: "a")
    upper = Thaum::Panel.new(child: box, join: :bottom)
    left  = Thaum::Panel.new(child: text("b"), join: %i[top right])
    right = Thaum::Panel.new(child: text("c"), join: %i[top left])
    layout = proc do
      vertical do
        region(height: 2) { upper }
        region(height: :fill) do
          horizontal do
            region(width: 4)     { left }
            region(width: :fill) { right }
          end
        end
      end
    end
    run_host(layout, cols: 7, rows: 5) do |h|
      theme = h.app.theme
      lit   = ->(x, y) { h.buffer.cell(x: x, y: y).style.fg == theme.accent }
      assert_same box, h.focused
      assert_equal "┬", h.buffer.cell(x: 3, y: 2).char
      assert (0..6).all? { |x| lit.call(x, 2) }, "upper's bottom outline"
      refute [[3, 3], [3, 4], [0, 4]].any? { |x, y| lit.call(x, y) }, "off upper's outline"
    end
  end

  def test_focus_moving_in_and_out_repaints_the_border
    a = Thaum::Checkbox.new(label: "a")
    b = Thaum::Checkbox.new(label: "b")
    panel = Thaum::Panel.new(child: a)
    layout = proc do
      vertical do
        region(height: 3)     { panel }
        region(height: :fill) { b }
      end
    end
    run_host(layout, cols: 10, rows: 4) do |h|
      theme = h.app.theme
      assert_equal theme.accent, h.buffer.cell(x: 0, y: 0).style.fg
      h.key(:tab)
      assert_same b, h.focused
      assert_equal theme.border, h.buffer.cell(x: 0, y: 0).style.fg
    end
  end
end
