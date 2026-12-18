# frozen_string_literal: true

require "test_helper"
require "io/console"

# TextArea submits on Ctrl-S by default. With IXON on, the tty line
# discipline would swallow 0x13 as XOFF and freeze output instead. Check in
# a real PTY that raw mode (IO#raw!, as Terminal#setup sets it) lets the
# byte through and that the parser decodes it as the key TextArea matches.
# Terminal#setup itself is not used: its stty save/restore runs against the
# process's stdin, which here is the test runner's terminal.
class TestTextAreaSubmitKeys < Minitest::Test
  def test_ctrl_s_reaches_the_app_as_a_ctrl_key_in_raw_mode
    begin
      require "pty"
    rescue LoadError
      skip "needs PTY"
    end

    PTY.open do |master, slave|
      slave.raw!
      master.write("\x13")
      assert slave.wait_readable(2), "0x13 never reached the app: IXON still on?"
      events = Thaum::EscapeParser.parse(slave.read_nonblock(16))

      assert_equal [Thaum::KeyEvent.new(key: "s", ctrl: true)], events
      assert_includes Thaum::TextArea::DEFAULT_SUBMIT_KEYS, events.first
    end
  end

  # Alt-Enter arrives as ESC + CR (Option-as-Meta on macOS terminals).
  def test_alt_enter_decodes_to_a_default_submit_key
    events = Thaum::EscapeParser.parse("\e\r")

    assert_equal [Thaum::KeyEvent.new(key: :enter, alt: true)], events
    assert_includes Thaum::TextArea::DEFAULT_SUBMIT_KEYS, events.first
  end
end
