# frozen_string_literal: true

require "test_helper"
require "io/console"

# Terminal saves the tty state in setup and restores it in teardown. Both must
# act on the Terminal's own input, not the process's stdin: here the input is
# a PTY and stdin is whatever the test runner has (a terminal, a pipe or
# /dev/null), so state taken from stdin can't put the PTY back.
class TestTerminalPty < Minitest::Test
  # The flags raw mode changes, as `stty -a` prints them ("echo" or "-echo").
  # A whole `stty -g` can't be compared: macOS sets PENDIN on the way back to
  # canonical mode, whoever restores it.
  RAW_FLAGS = %w[icanon isig iexten echo icrnl ixon opost].freeze

  def setup
    begin
      require "pty"
    rescue LoadError
      skip "needs PTY"
    end
    @master, @slave = PTY.open
  end

  def teardown
    [@master, @slave].each { |io| io&.close unless io&.closed? }
  end

  def test_teardown_restores_the_input_ptys_own_state
    @slave.echo = false # a setting the runner's stdin is unlikely to share
    before = mode_flags(@slave)
    terminal = Thaum::Terminal.new(input: @slave, output: StringIO.new)

    terminal.setup
    refute_equal before, mode_flags(@slave), "setup should have put the PTY in raw mode"

    terminal.teardown
    assert_equal before, mode_flags(@slave)
    refute @slave.echo?, "teardown turned echo back on: it restored another tty's state"
  end

  private

  # Runs stty with the tty as its stdin: portable to Linux and macOS, unlike
  # `stty -F` / `stty -f`.
  def mode_flags(io)
    words = IO.popen(%w[stty -a], in: io, err: File::NULL, &:read).split
    RAW_FLAGS.to_h { |flag| [flag, words.include?(flag)] }
  end
end
