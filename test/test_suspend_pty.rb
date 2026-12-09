# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "io/console"
require "tmpdir"

# End to end: an interactive bash runs a Thaum app in a real PTY, as a
# foreground job, and we type Ctrl-Z at it. Raw mode turns ISIG off, so the
# kernel never sends SIGTSTP; Thaum itself has to stop the process.
class TestSuspendPty < Minitest::Test
  LIB     = File.expand_path("../lib", __dir__)
  FIXTURE = File.expand_path("fixtures/suspend_app.rb", __dir__)
  ALT_SCREEN_ON = "\e[?1049h"

  def setup
    skip "needs PTY and job control" unless pty_available? && Signal.list.key?("TSTP")
    @bash = %w[/bin/bash /usr/bin/bash].find { |path| File.executable?(path) }
    skip "needs bash" unless @bash

    @dir = Dir.mktmpdir
    @output = +""
    @reader, @writer, @shell_pid = PTY.spawn({ "PS1" => "$ " }, @bash, "--norc", "--noprofile", "-i")
    @reader.winsize = [24, 80] # a new PTY is 0x0, which paints nothing
    @pump = Thread.new { loop { @output << @reader.readpartial(4096) } rescue nil } # rubocop:disable Style/RescueModifier
  end

  def teardown
    [@app_pid, @shell_pid].compact.each do |pid|
      Process.kill("CONT", pid)
      Process.kill("KILL", pid)
    rescue Errno::ESRCH
      nil
    end
    begin
      Process.wait(@shell_pid) if @shell_pid
    rescue Errno::ECHILD
      nil
    end
    @pump&.kill
    FileUtils.rm_rf(@dir) if @dir
  end

  def test_ctrl_z_stops_the_app_and_fg_resumes_it
    pid_file = File.join(@dir, "pid")
    @writer.write("ruby -I #{LIB} #{FIXTURE} #{pid_file}\n")
    wait_for("the app to start") { @output.include?(ALT_SCREEN_ON) && File.size?(pid_file) }
    @app_pid = Integer(File.read(pid_file))

    @writer.write("\x1a")
    wait_for("the app to stop") { state(@app_pid).start_with?("T") }

    @output.clear
    @writer.write("fg\n")
    wait_for("the app to resume and repaint") { @output.include?(ALT_SCREEN_ON) && @output.include?("ready") }
    refute state(@app_pid).start_with?("T")

    @writer.write("q")
    wait_for("the app to exit") { state(@app_pid).empty? }
  end

  private

  def pty_available?
    require "pty"
    true
  rescue LoadError
    false
  end

  def state(pid) = `ps -o stat= -p #{pid}`.strip

  def wait_for(what, timeout: 10)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
    until yield
      flunk "timed out waiting for #{what}; output: #{(@output[-300..] || @output).inspect}" if
        Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.05
    end
  end
end
