# frozen_string_literal: true

require "test_helper"

# Pins Thaum::Split's current sizing results, quirks included (see the
# "unspecified" and "overflow" cases).
class TestSplit < Minitest::Test
  def specs(*opts) = opts.map { |o| { opts: o } }

  def parent(width: 80, height: 24, x: 0, y: 0) = Thaum::Rect.new(x:, y:, width:, height:)

  def cols(*opts, **parent_kw)
    Thaum::Split.rects(parent: parent(**parent_kw), axis: :cols, specs: specs(*opts))
  end

  def rows(*opts, **parent_kw)
    Thaum::Split.rects(parent: parent(**parent_kw), axis: :rows, specs: specs(*opts))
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
end
