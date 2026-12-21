# frozen_string_literal: true

require "test_helper"

# Pins Thaum::Split's current sizing results, quirks included (see the
# "unspecified" and "overflow" cases).
class TestSplit < Minitest::Test
  # measured: stands for what a :content region's node measured (see
  # Layout): Split reads it from the spec's :content.
  def specs(*opts) = opts.map { |o| { opts: o.except(:measured), content: o[:measured] } }

  def parent(width: 80, height: 24, x: 0, y: 0) = Thaum::Rect.new(x:, y:, width:, height:)

  def cols(*opts, gap: 0, align: :left, **parent_kw)
    Thaum::Split.rects(parent: parent(**parent_kw), axis: :cols, specs: specs(*opts), gap:, align:)
  end

  def rows(*opts, gap: 0, align: :top, **parent_kw)
    Thaum::Split.rects(parent: parent(**parent_kw), axis: :rows, specs: specs(*opts), gap:, align:)
  end

  def widths(rects)  = rects.map(&:width)
  def heights(rects) = rects.map(&:height)
  def xs(rects)      = rects.map(&:x)
  def ys(rects)      = rects.map(&:y)

  def test_cols_fixed_then_fill
    r = cols({ width: 30 }, { width: :fill })

    assert_equal [30, 50], widths(r)
    assert_equal [0, 30], xs(r)
  end

  def test_cols_offset_parent_passes_y_and_height_through
    r = cols({ width: 10 }, { width: :fill }, x: 5, y: 3, width: 40, height: 7)

    assert_equal [5, 15], xs(r)
    assert_equal [3, 3], ys(r)
    assert_equal [7, 7], heights(r)
    assert_equal [10, 30], widths(r)
  end

  def test_rows_fixed_fill_fixed
    r = rows({ height: 1 }, { height: :fill }, { height: 1 })

    assert_equal [1, 22, 1], heights(r)
    assert_equal [0, 1, 23], ys(r)
  end

  def test_rows_offset_parent_passes_x_and_width_through
    r = rows({ height: 2 }, { height: :fill }, x: 4, y: 6, width: 9, height: 10)

    assert_equal [4, 4], xs(r)
    assert_equal [9, 9], widths(r)
    assert_equal [6, 8], ys(r)
    assert_equal [2, 8], heights(r)
  end

  def test_rows_reads_height_not_width
    r = rows({ height: 5, width: 50 }, { height: :fill, width: 1 })

    assert_equal [5, 19], heights(r)
  end

  def test_cols_reads_width_not_height
    r = cols({ width: 5, height: 50 }, { width: :fill, height: 1 })

    assert_equal [5, 75], widths(r)
  end

  def test_leftover_goes_to_last_fill
    r = cols({ width: :fill }, { width: :fill }, { width: :fill })

    assert_equal [26, 26, 28], widths(r)
    assert_equal [0, 26, 52], xs(r)
  end

  def test_leftover_goes_to_last_fill_when_a_fixed_region_follows
    r = cols({ width: :fill }, { width: :fill }, { width: 10 }, width: 81)

    assert_equal [35, 36, 10], widths(r)
    assert_equal [0, 35, 71], xs(r)
  end

  def test_leftover_on_rows
    r = rows({ height: :fill }, { height: 1 }, { height: :fill }, height: 24)

    assert_equal [11, 1, 12], heights(r)
    assert_equal [0, 11, 12], ys(r)
  end

  def test_percentage_floors
    r = cols({ width: "33%" }, { width: :fill })

    assert_equal [26, 54], widths(r)
  end

  def test_percentage_on_rows
    r = rows({ height: "50%" }, { height: "25%" }, { height: :fill }, height: 10)

    assert_equal [5, 2, 3], heights(r)
  end

  def test_no_fill_leaves_remainder_unallocated
    r = cols({ width: 10 }, { width: "10%" })

    assert_equal [10, 8], widths(r)
    assert_equal [0, 10], xs(r)
  end

  def test_empty_specs
    assert_empty cols
    assert_empty rows
  end

  def test_min_raises_a_fixed_size_without_shrinking_fill
    r = cols({ width: 5, min: 10 }, { width: :fill })

    assert_equal [10, 75], widths(r)
    assert_equal [0, 10], xs(r)
  end

  def test_max_clamps_a_fill_and_does_not_redistribute
    r = cols({ width: :fill, max: 20 }, { width: :fill })

    assert_equal [20, 40], widths(r)
    assert_equal [0, 20], xs(r)
  end

  def test_min_and_max_on_rows
    r = rows({ height: :fill, min: 30 }, { height: 4, max: 2 })

    assert_equal [30, 2], heights(r)
  end

  def test_max_wins_over_min
    r = cols({ width: 5, min: 10, max: 7 })

    assert_equal [7], widths(r)
  end

  def test_floor_at_zero_when_fixed_overflows_parent
    r = cols({ width: 100 }, { width: :fill })

    assert_equal [100, 0], widths(r)
  end

  def test_fills_get_nothing_when_fixed_overflows_parent
    r = cols({ width: 81 }, { width: :fill }, { width: :fill }, { width: :fill })

    assert_equal [81, 0, 0, 0], widths(r)
    assert_equal [81, 0, 0, 0, 0], widths(cols({ width: 81 }, *Array.new(4) { { width: :fill } }))
  end

  def test_floor_at_zero_for_negative_size
    r = rows({ height: -3 }, { height: :fill }, height: 10)

    assert_equal [0, 13], heights(r)
    assert_equal [0, 0], ys(r)
  end

  def test_zero_size_parent
    r = cols({ width: :fill }, { width: :fill }, width: 0)

    assert_equal [0, 0], widths(r)
  end

  # Current behavior, not necessarily intended: a region with no size is
  # sized like a fill but is not counted as one.
  def test_unspecified_region_takes_a_fill_share_uncounted
    r = cols({ width: :fill }, {})

    assert_equal [80, 80], widths(r)
  end

  def test_unspecified_region_after_last_fill_also_gets_leftover
    r = cols({ width: :fill }, { width: :fill }, {}, width: 81)

    assert_equal [40, 41, 41], widths(r)
  end

  def test_unspecified_region_with_no_fill_is_zero
    r = rows({}, { height: 3 })

    assert_equal [0, 3], heights(r)
  end

  def test_non_percent_string_is_sized_like_unspecified
    r = cols({ width: "12" }, { width: :fill })

    assert_equal [80, 80], widths(r)
  end

  # gap: space between regions, taken out before fills and percentages
  # are resolved.

  def test_gap_between_fixed_regions
    r = cols({ width: 10 }, { width: 10 }, { width: 10 }, gap: 2)

    assert_equal [10, 10, 10], widths(r)
    assert_equal [0, 12, 24], xs(r)
  end

  def test_gap_comes_out_before_fills
    r = cols({ width: :fill }, { width: :fill }, gap: 2)

    assert_equal [39, 39], widths(r)
    assert_equal [0, 41], xs(r)
  end

  def test_gap_comes_out_before_percentages
    r = rows({ height: "50%" }, { height: "50%" }, gap: 2, height: 10)

    assert_equal [4, 4], heights(r)
    assert_equal [0, 6], ys(r)
  end

  def test_gap_with_one_region_is_nothing
    r = cols({ width: :fill }, gap: 5)

    assert_equal [80], widths(r)
    assert_equal [0], xs(r)
  end

  def test_gap_on_offset_parent
    r = rows({ height: 2 }, { height: :fill }, gap: 1, x: 4, y: 6, width: 9, height: 10)

    assert_equal [6, 9], ys(r)
    assert_equal [2, 7], heights(r)
  end

  def test_gap_zero_is_the_default
    assert_equal widths(cols({ width: :fill }, { width: 10 })),
                 widths(cols({ width: :fill }, { width: 10 }, gap: 0))
  end

  # Fixed regions keep their size: the gaps shrink, evenly, to what they
  # leave, and never push a region further than it would be without them.
  def test_gaps_shrink_evenly_when_fixed_regions_leave_too_little
    r = cols({ width: 3 }, { width: 3 }, { width: 3 }, gap: 4, width: 13)

    assert_equal [3, 3, 3], widths(r)
    assert_equal [0, 5, 10], xs(r)
  end

  def test_gaps_drop_to_zero_when_fixed_regions_fill_the_parent
    r = cols({ width: 40 }, { width: 40 }, gap: 3)

    assert_equal [0, 40], xs(r)
  end

  def test_gaps_drop_to_zero_when_fixed_regions_overflow
    r = cols({ width: 81 }, { width: :fill }, gap: 3)

    assert_equal [81, 0], widths(r)
    assert_equal [0, 81], xs(r)
  end

  def test_gaps_shrink_to_fit_a_parent_smaller_than_the_gaps
    r = cols({ width: :fill }, { width: :fill }, { width: :fill }, gap: 3, width: 5)

    assert_equal [0, 0, 0], widths(r)
    assert_equal [0, 2, 4], xs(r)
  end

  def test_gap_in_a_zero_size_parent
    r = rows({ height: :fill }, { height: 1 }, gap: 2, height: 0)

    assert_equal [0, 1], heights(r)
    assert_equal [0, 0], ys(r)
  end

  def test_gap_after_a_max_capped_fill_stays_the_gap
    r = cols({ width: :fill, max: 10 }, { width: :fill }, gap: 2)

    assert_equal [10, 39], widths(r)
    assert_equal [0, 12], xs(r)
  end

  def test_gap_must_be_a_non_negative_integer
    [-1, 1.5, "2", nil].each do |bad|
      err = assert_raises(Thaum::LayoutError) { cols({ width: :fill }, gap: bad) }
      assert_match(/gap:/, err.message)
    end
  end

  # padding: the rect a region's child gets inside its slot.

  def pad(padding, **parent_kw) = Thaum::Split.pad(rect: parent(**parent_kw), padding:)

  def box(rect) = [rect.x, rect.y, rect.width, rect.height]

  def test_pad_integer_insets_every_side
    assert_equal [3, 4, 6, 2], box(pad(1, x: 2, y: 3, width: 8, height: 4))
  end

  def test_pad_zero_is_the_rect
    assert_equal [2, 3, 8, 4], box(pad(0, x: 2, y: 3, width: 8, height: 4))
  end

  def test_pad_per_side_hash
    r = pad({ top: 1, left: 2, right: 3 }, width: 20, height: 10)

    assert_equal [2, 1, 15, 9], box(r)
  end

  def test_pad_cut_to_fit_keeps_the_top_and_left_first
    assert_equal [3, 3, 0, 0], box(pad(3, width: 5, height: 4))
    assert_equal [0, 1, 10, 0], box(pad({ top: 2, bottom: 2 }, width: 10, height: 1))
  end

  def test_pad_never_leaves_the_rect
    [0, 1, 2, 5].each do |size|
      r = pad({ top: 4, left: 4, bottom: 4, right: 4 }, x: 7, y: 9, width: size, height: size)

      assert_operator r.width, :>=, 0
      assert_operator r.height, :>=, 0
      assert_operator r.x, :>=, 7
      assert_operator r.y, :>=, 9
      assert_operator r.x + r.width, :<=, 7 + size
      assert_operator r.y + r.height, :<=, 9 + size
    end
  end

  def test_pad_rejects_bad_values
    [-1, 1.5, "1", nil, { top: -1 }, { top: "1" }, { up: 1 }, [1, 2]].each do |bad|
      err = assert_raises(Thaum::LayoutError, "padding: #{bad.inspect}") { pad(bad) }
      assert_match(/padding:/, err.message)
    end
  end

  # align: where the regions sit along the axis when they leave part of it
  # unused.

  def test_align_center_splits_the_unused_space
    r = cols({ width: 10 }, { width: 20 }, align: :center, width: 41)

    assert_equal [5, 15], xs(r)
    assert_equal [10, 20], widths(r)
  end

  def test_align_right_pushes_regions_to_the_far_edge
    assert_equal [50, 60], xs(cols({ width: 10 }, { width: 20 }, align: :right))
  end

  def test_align_on_rows
    assert_equal [10, 12], ys(rows({ height: 2 }, { height: 3 }, align: :bottom, height: 15))
    assert_equal [5, 7], ys(rows({ height: 2 }, { height: 3 }, align: :center, height: 15))
    assert_equal [0, 2], ys(rows({ height: 2 }, { height: 3 }, align: :top, height: 15))
  end

  def test_align_counts_gaps_as_used
    r = cols({ width: 10 }, { width: 10 }, gap: 2, align: :center, width: 30)

    assert_equal [4, 16], xs(r)
  end

  def test_align_moves_the_space_a_max_capped_fill_leaves
    r = cols({ width: :fill, max: 20 }, { width: :fill, max: 20 }, align: :right)

    assert_equal [40, 60], xs(r)
  end

  def test_align_does_nothing_when_fills_use_the_whole_axis
    r = cols({ width: 10 }, { width: :fill }, align: :right)

    assert_equal [0, 10], xs(r)
  end

  def test_align_does_nothing_when_regions_overflow
    assert_equal [0, 81], xs(cols({ width: 81 }, { width: 5 }, align: :center))
    assert_equal [0, 81], xs(cols({ width: 81 }, { width: 5 }, align: :right))
  end

  def test_align_in_a_zero_size_parent
    assert_equal [3], xs(cols({ width: 4 }, align: :right, x: 3, width: 0))
  end

  def test_align_takes_the_words_of_its_axis
    err = assert_raises(Thaum::LayoutError) { cols({ width: 1 }, align: :top) }
    assert_match(/align: :top.*:left, :center or :right/, err.message)

    err = assert_raises(Thaum::LayoutError) { rows({ height: 1 }, align: :right) }
    assert_match(/align: :right.*:top, :center or :bottom/, err.message)
  end

  # :content: a region as big as its node measured, sized like a fixed
  # size but never more than the fixed and percentage regions leave.

  def test_content_is_sized_like_a_fixed_size
    r = cols({ width: :content, measured: { width: 12, height: 1 } }, { width: :fill })

    assert_equal [12, 68], widths(r)
  end

  def test_content_without_a_measurement_is_sized_as_a_fill
    assert_equal [40, 40], widths(cols({ width: :content }, { width: :fill }))
    assert_equal [40, 40], widths(cols({ width: :content, measured: { height: 3 } }, { width: :fill }))
  end

  def test_content_takes_min_and_max
    assert_equal [5, 75], widths(cols({ width: :content, max: 5, measured: { width: 12 } }, { width: :fill }))
    assert_equal [20, 60], widths(cols({ width: :content, min: 20, measured: { width: 12 } }, { width: :fill }))
  end

  def test_content_gets_no_more_than_fixed_regions_leave
    r = cols({ width: :content, measured: { width: 20 } }, { width: 70 }, { width: :fill })

    assert_equal [10, 70, 0], widths(r)
    assert_equal [0, 10, 80], xs(r)
  end

  def test_content_regions_share_the_room_in_order
    r = rows({ height: :content, measured: { height: 20 } }, { height: :content, measured: { height: 20 } }, height: 30)

    assert_equal [20, 10], heights(r)
  end

  def test_content_room_ignores_a_negative_fixed_size
    # A negative size is floored at 0, so it frees no room for the content.
    assert_equal [0, 10], heights(rows({ height: -3 }, { height: :content, measured: { height: 20 } }, height: 10))
  end

  def test_content_is_zero_when_fixed_regions_overflow
    r = cols({ width: 81 }, { width: :content, measured: { width: 4 } })

    assert_equal [81, 0], widths(r)
  end

  def test_content_comes_after_gaps
    r = cols({ width: :content, measured: { width: 9 } }, { width: :content, measured: { width: 9 } },
             gap: 2, width: 10)

    assert_equal [8, 0], widths(r)
    assert_equal [0, 10], xs(r)
  end

  def test_content_in_a_zero_size_parent
    assert_equal [0], heights(rows({ height: :content, measured: { height: 3 } }, height: 0))
  end

  def test_content_regions_can_be_aligned_as_a_group
    r = cols({ width: :content, measured: { width: 4 } }, { width: :content, measured: { width: 6 } },
             align: :center, width: 20)

    assert_equal [5, 9], xs(r)
  end

  # The cross axis: a region whose cross size is :content is as wide (in a
  # vertical) or as tall (in a horizontal) as its node measured, placed by
  # its own align:.

  def test_cross_content_narrows_the_region
    r = rows({ height: 1, width: :content, measured: { width: 10 } }, { height: :fill })

    assert_equal [10, 80], widths(r)
    assert_equal [0, 0], xs(r)
  end

  def test_cross_content_is_placed_by_the_regions_align
    center = rows({ height: 1, width: :content, align: :center, measured: { width: 10 } }, x: 2, width: 41)
    right  = cols({ width: 3, height: :content, align: :bottom, measured: { height: 4 } }, y: 1, height: 10)

    assert_equal [17], xs(center)
    assert_equal [7], ys(right)
    assert_equal [4], heights(right)
  end

  def test_cross_content_is_cut_to_the_parent
    r = rows({ height: 1, width: :content, align: :right, measured: { width: 90 } })

    assert_equal [80], widths(r)
    assert_equal [0], xs(r)
  end

  def test_cross_content_without_a_measurement_spans_the_parent
    assert_equal [80], widths(rows({ height: 1, width: :content, align: :center }))
  end

  def test_cross_size_other_than_content_still_raises_in_layout_only
    # Split reads only :content on the cross axis; Layout rejects the rest.
    assert_equal [80], widths(rows({ height: 1, width: 5 }))
  end

  def test_region_align_needs_cross_content
    err = assert_raises(Thaum::LayoutError) { rows({ height: 1, align: :center }) }
    assert_match(/align:.*width: :content/, err.message)
  end

  def test_region_align_takes_the_words_of_the_cross_axis
    err = assert_raises(Thaum::LayoutError) do
      rows({ height: 1, width: :content, align: :bottom, measured: { width: 3 } })
    end
    assert_match(/align: :bottom.*:left, :center or :right/, err.message)
  end

  def test_region_align_words_are_checked_without_a_measurement
    err = assert_raises(Thaum::LayoutError) { rows({ height: 1, width: :content, align: :bottom }) }
    assert_match(/align: :bottom.*:left, :center or :right/, err.message)
  end
end
