# frozen_string_literal: true

require "test_helper"
require "minitest/mock"
require "open3"

class TestTerminal < Minitest::Test
  class FakeInput
    def raw! = nil
    # rows, cols — same order as IO#winsize
    def winsize = [24, 80]
  end

  def setup
    @output = StringIO.new
    @terminal = Thaum::Terminal.new(input: FakeInput.new, output: @output, tmux: nil)
  end

  # A Terminal inside tmux whose options read as +options+, counting lookups.
  def tmux_terminal(options)
    @tmux_lookups = []
    tmux = lambda do |name|
      @tmux_lookups << name
      options[name]
    end
    Thaum::Terminal.new(input: FakeInput.new, output: @output, tmux:)
  end

  def test_setup_enters_alt_screen_and_hides_cursor
    @terminal.setup
    assert_includes @output.string, "\e[?1049h"
    assert_includes @output.string, "\e[?25l"
  end

  def test_setup_enables_bracketed_paste_and_mouse
    @terminal.setup
    assert_includes @output.string, "\e[?2004h"
    assert_includes @output.string, "\e[?1006h"
    assert_includes @output.string, "\e[?1003h"
  end

  def test_teardown_reverses_setup
    @terminal.setup
    @output.truncate(0)
    @output.rewind
    @terminal.teardown
    written = @output.string
    assert_includes written, "\e[?1003l"
    assert_includes written, "\e[?1006l"
    assert_includes written, "\e[?2004l"
    assert_includes written, "\e[?25h"
    assert_includes written, "\e[?1049l"
  end

  def test_teardown_shows_cursor_before_exiting_alt_screen
    @terminal.setup
    @output.truncate(0)
    @output.rewind
    @terminal.teardown
    written = @output.string
    assert written.index("\e[?25h") < written.index("\e[?1049l"),
           "cursor must be shown before exiting alt screen"
  end

  # OSC 52, clipboard "c", base64 of the UTF-8 bytes, BEL-terminated.
  def test_copy_to_clipboard_writes_osc52_with_base64_payload
    @terminal.copy_to_clipboard("héllo 😀")

    assert_equal "\e]52;c;aMOpbGxvIPCfmIA=\a", @output.string
  end

  def test_copy_to_clipboard_sends_line_breaks_inside_the_payload
    @terminal.copy_to_clipboard("a\nb")

    assert_equal "\e]52;c;YQpi\a", @output.string
  end

  # DCS passthrough: ESC P tmux; <inner, every ESC doubled> ESC \\
  def test_seq_tmux_passthrough_doubles_every_escape_and_ends_with_st
    assert_equal "\ePtmux;\e\e]52;c;YQ==\a\e\\", Thaum::Seq.tmux_passthrough("\e]52;c;YQ==\a")
    assert_equal "\ePtmux;\e\e[1m\e\e[0m\e\\", Thaum::Seq.tmux_passthrough("\e[1m\e[0m")
  end

  def test_copy_inside_tmux_with_set_clipboard_on_sends_plain_osc52
    term = tmux_terminal("set-clipboard" => "on", "allow-passthrough" => "on")
    term.copy_to_clipboard("a")

    assert_equal "\e]52;c;YQ==\a", @output.string, "tmux forwards it itself; wrapping too would send it twice"
  end

  def test_copy_inside_tmux_with_only_passthrough_wraps_osc52_in_dcs
    %w[on all].each do |value|
      @output = StringIO.new
      term = tmux_terminal("set-clipboard" => "external", "allow-passthrough" => value)
      term.copy_to_clipboard("a")

      assert_equal "\ePtmux;\e\e]52;c;YQ==\a\e\\", @output.string, "allow-passthrough #{value}"
    end
  end

  def test_copy_inside_tmux_reads_the_options_once_per_terminal
    term = tmux_terminal("set-clipboard" => "external", "allow-passthrough" => "on")
    term.copy_to_clipboard("a")
    term.copy_to_clipboard("b")

    assert_equal %w[set-clipboard allow-passthrough], @tmux_lookups
  end

  def test_copy_inside_tmux_with_neither_option_sends_plain_and_warns_once
    term = tmux_terminal("set-clipboard" => "external", "allow-passthrough" => "off")
    err = capture_io do
      term.copy_to_clipboard("a")
      term.copy_to_clipboard("a")
    end.last

    assert_equal "\e]52;c;YQ==\a" * 2, @output.string
    assert_equal 1, err.scan("[Thaum]").size, err
    assert_includes err, "set -g set-clipboard on"
    assert_includes err, "allow-passthrough on"
  end

  # tmux missing or too old to know the option: treat it as off.
  def test_copy_inside_tmux_when_options_cannot_be_read_sends_plain
    term = tmux_terminal({})
    capture_io { term.copy_to_clipboard("a") }

    assert_equal "\e]52;c;YQ==\a", @output.string
  end

  def test_tmux_show_option_reads_effective_values_through_show_options
    calls = []
    status = Struct.new(:success?).new(true)
    capture = lambda do |*args, **|
      calls << args
      ["on\n", status]
    end
    Open3.stub(:capture2, capture) do
      assert_equal "on", Thaum::Terminal::TMUX_SHOW_OPTION.call("set-clipboard")
      assert_equal "on", Thaum::Terminal::TMUX_SHOW_OPTION.call("allow-passthrough")
    end

    assert_equal %w[tmux show-options -sqv set-clipboard], calls[0]
    assert_equal %w[tmux show-options -pAqv allow-passthrough], calls[1]
  end

  def test_tmux_show_option_returns_nil_when_tmux_fails
    Open3.stub(:capture2, ->(*, **) { raise Errno::ENOENT }) do
      assert_nil Thaum::Terminal::TMUX_SHOW_OPTION.call("set-clipboard")
    end
    failed = Struct.new(:success?).new(false)
    Open3.stub(:capture2, ->(*, **) { ["", failed] }) do
      assert_nil Thaum::Terminal::TMUX_SHOW_OPTION.call("set-clipboard")
    end
  end

  def test_size_returns_width_height
    assert_equal [80, 24], @terminal.size
  end
end
