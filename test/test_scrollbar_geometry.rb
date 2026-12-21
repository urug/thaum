# frozen_string_literal: true

require "test_helper"

# The thumb's size and place on its own, without a Sigil: Scrollbar.thumb
# and Scrollbar.offset_at.
class TestScrollbarGeometry < Minitest::Test
  def thumb(track:, offset:, content:, viewport:)
    Thaum::Scrollbar.thumb(track: track, offset: offset, content: content, viewport: viewport)
  end

  # --- No thumb when everything fits ---

  def test_no_thumb_when_content_is_shorter_than_the_viewport
    assert_nil thumb(track: 10, offset: 0, content: 4, viewport: 10)
  end

  def test_no_thumb_when_content_equals_the_viewport
    assert_nil thumb(track: 10, offset: 0, content: 10, viewport: 10)
  end

  def test_no_thumb_when_there_is_no_content
    assert_nil thumb(track: 10, offset: 0, content: 0, viewport: 10)
  end

  def test_no_thumb_on_an_empty_track
    assert_nil thumb(track: 0, offset: 0, content: 100, viewport: 10)
  end

  # --- Size ---

  def test_thumb_length_is_viewport_over_content_of_the_track
    assert_equal 5, thumb(track: 10, offset: 0, content: 20, viewport: 10).length
    assert_equal 4, thumb(track: 20, offset: 0, content: 50, viewport: 10).length
  end

  def test_thumb_is_at_least_one_cell_for_much_longer_content
    assert_equal 1, thumb(track: 10, offset: 0, content: 100_000, viewport: 10).length
  end

  # Content one row past the viewport would round to a full-track thumb
  # that can't move; it stays one cell short, so the bar shows there is more.
  def test_thumb_is_shorter_than_the_track_whenever_content_overflows
    assert_equal 9, thumb(track: 10, offset: 0, content: 21, viewport: 20).length
  end

  def test_a_one_cell_track_is_all_thumb
    assert_equal Thaum::Scrollbar::Thumb.new(start: 0, length: 1),
                 thumb(track: 1, offset: 5, content: 20, viewport: 10)
  end

  # --- Position ---

  def test_thumb_is_flush_with_the_start_at_offset_zero
    assert_equal 0, thumb(track: 10, offset: 0, content: 100, viewport: 10).start
  end

  def test_thumb_is_flush_with_the_end_at_the_last_offset
    t = thumb(track: 10, offset: 90, content: 100, viewport: 10)
    assert_equal 10, t.start + t.length
  end

  def test_thumb_moves_in_proportion_to_the_offset
    assert_equal 4, thumb(track: 10, offset: 40, content: 100, viewport: 10).start
  end

  # Rounding alone would put the thumb flush with an end one row away from
  # it, so the bar would claim the view is at the top or bottom when it isn't.
  def test_thumb_leaves_the_ends_whenever_the_offset_does
    assert_equal 1, thumb(track: 10, offset: 1, content: 1000, viewport: 10).start
    near_end = thumb(track: 10, offset: 989, content: 1000, viewport: 10)
    assert_equal 9, near_end.start + near_end.length
  end

  def test_an_offset_out_of_range_is_clamped
    assert_equal 0, thumb(track: 10, offset: -5, content: 100, viewport: 10).start
    past = thumb(track: 10, offset: 500, content: 100, viewport: 10)
    assert_equal 10, past.start + past.length
  end

  # --- Offset for a thumb position (dragging) ---

  def test_offset_at_maps_thumb_start_back_to_an_offset
    assert_equal 0,  Thaum::Scrollbar.offset_at(start: 0, track: 10, length: 1, max_offset: 90)
    assert_equal 90, Thaum::Scrollbar.offset_at(start: 9, track: 10, length: 1, max_offset: 90)
    assert_equal 40, Thaum::Scrollbar.offset_at(start: 4, track: 10, length: 1, max_offset: 90)
  end

  def test_offset_at_clamps_a_start_past_either_end
    assert_equal 0,  Thaum::Scrollbar.offset_at(start: -3, track: 10, length: 5, max_offset: 50)
    assert_equal 50, Thaum::Scrollbar.offset_at(start: 99, track: 10, length: 5, max_offset: 50)
  end

  def test_offset_at_is_zero_when_the_thumb_cannot_move
    assert_equal 0, Thaum::Scrollbar.offset_at(start: 0, track: 1, length: 1, max_offset: 50)
  end
end
