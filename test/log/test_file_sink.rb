# frozen_string_literal: true

require "test_helper"
require "minitest/mock"
require "tmpdir"

class TestFileSink < Minitest::Test
  def setup
    @dir  = Dir.mktmpdir("thaum-log")
    @path = File.join(@dir, "thaum.log")
  end

  def teardown
    FileUtils.remove_entry(@dir) if @dir && File.exist?(@dir)
  end

  def test_write_appends_line_verbatim_with_newline
    sink = Thaum::Log::FileSink.new(@path)
    sink.open
    sink.write("12:00:00.000 INFO  hello")
    sink.close

    assert_equal "12:00:00.000 INFO  hello\n", File.read(@path)
  end

  def test_open_truncates_existing_file
    File.write(@path, "stale from a previous run\n")
    sink = Thaum::Log::FileSink.new(@path)
    sink.open
    sink.write("fresh")
    sink.close

    assert_equal "fresh\n", File.read(@path)
  end

  def test_concurrent_writes_produce_intact_lines
    sink = Thaum::Log::FileSink.new(@path)
    sink.open
    threads = 8.times.map do |t|
      Thread.new { 50.times { |i| sink.write("thread-#{t}-line-#{i}-#{'x' * 40}") } }
    end
    threads.each(&:join)
    sink.close

    lines = File.readlines(@path, chomp: true)
    assert_equal 400, lines.size
    # Every line is whole — no interleaving corrupted a record.
    assert(lines.all? { |l| l.match?(/\Athread-\d-line-\d+-x{40}\z/) })
  end

  def test_write_after_close_is_a_noop
    sink = Thaum::Log::FileSink.new(@path)
    sink.open
    sink.close
    assert_nil sink.write("after close") # does not raise
    assert_equal "", File.read(@path)
  end

  # An IO whose write parks until released, to hold a write in progress.
  class ParkedIO
    attr_accessor :sync
    attr_reader :started, :release, :calls

    def initialize
      @started = Thread::Queue.new
      @release = Thread::Queue.new
      @calls   = []
    end

    def write(_line)
      @started << true
      @release.pop
      @calls << :written
    end

    def close = @calls << :closed
  end

  def test_close_waits_for_a_write_in_progress
    io = ParkedIO.new
    sink = File.stub(:open, io) { Thaum::Log::FileSink.new(@path).open }
    writer = Thread.new { sink.write("from a pool thread") }
    io.started.pop
    closer = Thread.new { sink.close }
    Thread.pass until closer.stop? # blocked on the write, or already finished
    io.release << true
    [writer, closer].each(&:join)

    assert_equal %i[written closed], io.calls
  end
end
