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

  # Terminal encodes each copy when it's made, so a later change to the
  # same String must not rewrite what was recorded.
  def test_fake_terminal_records_each_copy_as_it_was
    term = Thaum::Test::FakeTerminal.new(cols: 80, rows: 24)
    text = +"first"
    term.copy_to_clipboard(text)
    text.replace("second")
    term.copy_to_clipboard(text)

    assert_equal %w[first second], term.clipboard_writes
  end

  def test_capturing_renderer_stores_last_buffer_and_counts_frames
    rend = Thaum::Test::CapturingRenderer.new
    assert_nil rend.buffer
    assert_equal 0, rend.frames

    buf = Thaum::Rendering::Buffer.new(width: 3, height: 1)
    rend.present(buf)
    assert_same buf, rend.buffer
    assert_equal 1, rend.frames
  end
end
