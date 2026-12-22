# frozen_string_literal: true

require "test_helper"

class TestSpinnerWidget < Minitest::Test
  # Spinner registers its timer on mount, so tests mount before advancing.
  # thaum_advance_timers stands in for the tick dispatch that drives it live.
  def spinner(**)
    Thaum::Spinner.new(**).tap(&:on_mount)
  end

  def buffer(w: 4, h: 1) = Thaum::Rendering::Buffer.new(width: w, height: h)

  def canvas(buf)
    Thaum::Rendering::Canvas.new(buffer: buf,
                                 rect: Thaum::Rect.new(x: 0, y: 0, width: buf.width, height: buf.height))
  end

  def theme = Thaum::Themes[:catppuccin_mocha]

  def test_default_frame_is_zero
    assert_equal 0, Thaum::Spinner.new.frame
  end

  def test_default_frames_have_more_than_one_element
    assert_operator Thaum::Spinner.new.frames.length, :>, 1
  end

  def test_focusable_is_false
    refute Thaum::Spinner.new.focusable?
  end

  def test_unmounted_spinner_schedules_nothing
    assert_equal 0, Thaum::Spinner.new.scheduler.count
  end

  def test_mount_schedules_one_recurring_timer
    assert_equal 1, spinner(interval: 0.1).scheduler.count
  end

  def test_advance_below_interval_does_not_advance_frame
    s = spinner(interval: 0.1)
    s.thaum_advance_timers(0.05)

    assert_equal 0, s.frame
  end

  def test_advance_at_or_above_interval_advances_frame
    s = spinner(interval: 0.1)
    s.thaum_advance_timers(0.1)

    assert_equal 1, s.frame
  end

  def test_advance_accumulates_remainder
    s = spinner(interval: 0.1)
    s.thaum_advance_timers(0.07)
    s.thaum_advance_timers(0.05)  # cumulative 0.12 → one advance, 0.02 of overshoot

    assert_equal 1, s.frame

    s.thaum_advance_timers(0.08)  # 0.08 + 0.02 → another advance

    assert_equal 2, s.frame
  end

  def test_frame_wraps
    s = spinner(frames: %w[a b c], interval: 0.1)
    3.times { s.thaum_advance_timers(0.1) }

    assert_equal 0, s.frame
  end

  def test_large_delta_advances_a_single_frame
    s = spinner(frames: %w[a b c d], interval: 0.1)
    s.thaum_advance_timers(0.35)

    assert_equal 1, s.frame, "the scheduler drops the backlog rather than fast-forwarding"
  end

  def test_render_writes_current_frame
    s = spinner(frames: %w[X Y], interval: 0.1)
    buf = buffer
    s.render(canvas: canvas(buf), theme: theme)

    assert_equal "X", buf.row_text(y: 0)[0]

    s.thaum_advance_timers(0.1)
    s.render(canvas: canvas(buf), theme: theme)

    assert_equal "Y", buf.row_text(y: 0)[0]
  end

  def test_advance_requests_render_when_frame_changes
    rerendered = false
    s = spinner(frames: %w[a b], interval: 0.1)
    s.define_singleton_method(:request_render) { rerendered = true }
    s.thaum_advance_timers(0.1)

    assert rerendered
  end

  def test_advance_below_interval_does_not_request_render
    rerendered = false
    s = spinner(frames: %w[a b], interval: 0.1)
    s.define_singleton_method(:request_render) { rerendered = true }
    s.thaum_advance_timers(0.05)

    refute rerendered
  end

  def test_single_frame_does_not_request_render
    rerendered = false
    s = spinner(frames: %w[only], interval: 0.1)
    s.define_singleton_method(:request_render) { rerendered = true }
    s.thaum_advance_timers(0.1)

    refute rerendered
    assert_equal 0, s.frame
  end

  def test_content_size_is_its_widest_frame
    assert_equal({ width: 1, height: 1 }, Thaum::Spinner.new.content_size(width: 80, height: 24))
    assert_equal({ width: 3, height: 1 }, Thaum::Spinner.new(frames: %w[. .. ...]).content_size(width: 80, height: 24))
  end

  def test_content_size_measures_frames_as_they_are_drawn
    assert_equal({ width: 2, height: 1 }, Thaum::Spinner.new(frames: [1, 22]).content_size(width: 80, height: 24))
    assert_equal({ width: 3, height: 1 },
                 Thaum::Spinner.new(frames: [[["ab", nil], ["c", nil]], "d"]).content_size(width: 80, height: 24))
  end
end
