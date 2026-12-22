# frozen_string_literal: true

require "test_helper"
require "stringio"
require "timeout"

# A read error other than IOError (Errno::EIO when the terminal hangs up,
# Errno::EBADF when stdin is closed underneath it) must not kill the reader
# thread silently: the app would keep running with no input, and Ctrl-C
# could no longer quit it.
class TestInputReaderFailure < Minitest::Test
  class FailingIO
    def initialize(error) = (@error = error)
    def readpartial(_n) = raise(@error)
    def wait_readable(_timeout) = true
  end

  def setup
    @queue = Thread::Queue.new
  end

  def teardown
    @reader&.stop
  end

  [Errno::EIO, Errno::EBADF].each do |error|
    define_method(:"test_#{error.name.split('::').last.downcase}_queues_input_lost_and_ends_the_thread") do
      @reader = Thaum::Input::Reader.new(input: FailingIO.new(error.new), queue: @queue)
      _out, err = capture_io do
        @reader.start
        @reader.stop
      end

      refute @reader.alive?
      assert_equal [:input_lost], drain
      assert_match(/input reader.*#{Regexp.escape(error.name)}/, err)
    end
  end

  # A parse bug's message can quote the bytes the user typed.
  def test_the_warning_redacts_quoted_values_in_the_message
    @reader = Thaum::Input::Reader.new(input: FailingIO.new(RuntimeError.new('bad input "hunter2"')), queue: @queue)
    _out, err = capture_io do
      @reader.start
      @reader.stop
    end

    assert_match(/input reader stopped: RuntimeError: bad input String\[7\]$/, err)
    refute_includes err, "hunter2"
  end

  # Fails the first write (the reader's warning) like a hung-up terminal, then
  # accepts the rest so a regression's thread-death report can't crash the run.
  class DyingStderr < StringIO
    def write(*)
      return super if @failed

      @failed = true
      raise Errno::EIO
    end
  end

  # stderr is usually the same terminal that just hung up, so the warning
  # itself can fail. The quit marker must still be queued.
  def test_input_lost_is_queued_when_the_warning_cannot_be_written
    dead_stderr = DyingStderr.new
    @reader = Thaum::Input::Reader.new(input: FailingIO.new(Errno::EIO.new), queue: @queue)
    begin
      saved = $stderr
      $stderr = dead_stderr
      @reader.start
      marker = @queue.pop(timeout: 1)
      Timeout.timeout(1) { sleep 0.01 while @reader.alive? }
    ensure
      $stderr = saved
    end

    assert_equal :input_lost, marker
    @reader.stop # re-raises if the warning's failure killed the thread
    assert_empty drain
  end

  private

  def drain
    events = []
    events << @queue.pop until @queue.empty?
    events
  end
end
