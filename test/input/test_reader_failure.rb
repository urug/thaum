# frozen_string_literal: true

require "test_helper"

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

  private

  def drain
    events = []
    events << @queue.pop until @queue.empty?
    events
  end
end
