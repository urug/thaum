# frozen_string_literal: true

require "io/console"
require "open3"

module Thaum
  # Manages terminal setup and teardown: alternate screen, cursor, mouse, and bracketed paste.
  class Terminal
    # The effective value of a tmux option for the current pane, or nil when
    # tmux can't be asked or doesn't know the option. set-clipboard is a
    # server option; allow-passthrough is a pane option that inherits from
    # the window and global ones, which -A resolves.
    TMUX_SHOW_OPTION = lambda do |name|
      scope = name == "set-clipboard" ? "-sqv" : "-pAqv"
      out, status = Open3.capture2("tmux", "show-options", scope, name, err: File::NULL)
      out.strip if status.success?
    rescue SystemCallError
      nil
    end

    TMUX_CLIPBOARD_HELP = "copy_to_clipboard inside tmux: the outer terminal won't see the copy. " \
                          "Add `set -g set-clipboard on` (or `set -g allow-passthrough on`) to tmux.conf"
    private_constant :TMUX_CLIPBOARD_HELP

    # Cursor shown before leaving the alt screen.
    TEARDOWN_SEQUENCES = [
      Seq::ANY_MOTION_OFF, Seq::SGR_MOUSE_OFF, Seq::BRACKETED_PASTE_OFF, Seq::CURSOR_SHOW, Seq::ALT_SCREEN_OFF
    ].freeze
    private_constant :TEARDOWN_SEQUENCES

    # +tmux+ looks up a tmux option by name (see TMUX_SHOW_OPTION), or is
    # nil outside tmux.
    def initialize(input: $stdin, output: $stdout, tmux: ENV.key?("TMUX") ? TMUX_SHOW_OPTION : nil)
      @input = input
      @output = output
      @tmux = tmux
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

    # Undo setup. The tty leaves raw mode whatever happens to the escape
    # writes, and a write that fails (the output closed under us) doesn't
    # skip the ones after it. The first write failure is raised once
    # everything has been tried, so the caller can log it.
    def teardown
      failure = nil
      TEARDOWN_SEQUENCES.each do |seq|
        write seq
      rescue SystemCallError, IOError => e
        failure ||= e
      end
      raise failure if failure
    ensure
      stty_restore(@original_stty)
    end

    def size
      rows, cols = @input.winsize
      [cols, rows]
    end

    # Ask the terminal to put text on the system clipboard (OSC 52). It
    # travels in-band, so it works over SSH; whether it lands is up to the
    # terminal, which sends no reply. Inside tmux it goes out plain or in
    # DCS passthrough, whichever tmux is set up to forward (never both).
    # See "Copying to the clipboard" in the README.
    def copy_to_clipboard(text)
      osc = Seq.clipboard(text)
      write(tmux_passthrough? ? Seq.tmux_passthrough(osc) : osc)
      @output.flush
    end

    private

    def write(str) = @output.write(str)

    # Whether OSC 52 must be wrapped to get past tmux. tmux's options are
    # read on the first copy and kept for this Terminal's life. With
    # set-clipboard on, tmux forwards the plain sequence itself, so wrapping
    # it as well would set the clipboard twice.
    def tmux_passthrough?
      return @tmux_passthrough unless @tmux_passthrough.nil?

      @tmux_passthrough = tmux_route == :passthrough
    end

    def tmux_route
      return :plain if @tmux.nil? || @tmux.call("set-clipboard") == "on"
      return :passthrough if %w[on all].include?(@tmux.call("allow-passthrough"))

      Thaum.warn_internal(TMUX_CLIPBOARD_HELP, level: :warn)
      :plain
    end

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
