# frozen_string_literal: true

require "io/console"

module Thaum
  # Manages terminal setup and teardown: alternate screen, cursor, mouse, and bracketed paste.
  class Terminal
    def initialize(input: $stdin, output: $stdout)
      @input = input
      @output = output
    end

    def setup
      @original_stty = stty_save
      @input.raw!
      write Seq::ALT_SCREEN_ON
      write Seq::CURSOR_HIDE
      write Seq::BRACKETED_PASTE_ON
      write Seq::SGR_MOUSE_ON
      write Seq::ANY_MOTION_ON
    end

    def teardown
      write Seq::ANY_MOTION_OFF
      write Seq::SGR_MOUSE_OFF
      write Seq::BRACKETED_PASTE_OFF
      write Seq::CURSOR_SHOW
      write Seq::ALT_SCREEN_OFF
      stty_restore(@original_stty)
    end

    def size
      rows, cols = @input.winsize
      [cols, rows]
    end

    # Ask the terminal to put text on the system clipboard (OSC 52). It
    # travels in-band, so it works over SSH; whether it lands is up to the
    # terminal. See "Copying to the clipboard" in the README.
    def copy_to_clipboard(text)
      write Seq.clipboard(text)
      @output.flush
    end

    private

    def write(str) = @output.write(str)

    # The full termios state of @input (IO::ConsoleMode), or nil when @input
    # is not a tty. Read and written through @input's own fd, never the
    # process's stdin, so a Terminal on another tty (a PTY) restores that one.
    def stty_save
      return unless @input.respond_to?(:console_mode) && @input.tty?

      @input.console_mode
    rescue SystemCallError
      nil
    end

    def stty_restore(mode)
      @input.console_mode = mode if mode
    rescue SystemCallError, IOError
      nil
    end
  end
end
