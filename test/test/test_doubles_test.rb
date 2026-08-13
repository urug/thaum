# frozen_string_literal: true

require "test_helper"
require "thaum/test"

class TestDoubles < Minitest::Test
  def test_fake_terminal_reports_fixed_size
    term = Thaum::Test::FakeTerminal.new(cols: 80, rows: 24)
    assert_nil term.setup
    assert_nil term.teardown
    assert_equal [80, 24], term.size
  end

  def test_capturing_renderer_stores_last_buffer_and_counts_frames
    rend = Thaum::Test::CapturingRenderer.new
    assert_nil rend.buffer
    assert_equal 0, rend.frames

    buf = Thaum::Rendering::Buffer.new(width: 3, height: 1)
    rend.render(buf)
    assert_same buf, rend.buffer
    assert_equal 1, rend.frames
  end
end
