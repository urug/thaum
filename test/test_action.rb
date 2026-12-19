# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class TestAction < Minitest::Test
  ResultLoadedEvent = Thaum::Event.define(:value)

  def setup
    @queue = Thread::Queue.new
    @prev_queue = Thaum::Action.queue
    @prev_pool  = Thaum::Action.pool
    Thaum::Action.queue = @queue
    Thaum::Action.pool  = Concurrent::ImmediateExecutor.new
  end

  def teardown
    Thaum::Action.queue = @prev_queue
    Thaum::Action.pool  = @prev_pool
  end

  class Fetcher
    include Thaum::Action

    def fetch(value)
      emit ResultLoadedEvent.new(value: value * 2)
    end

    private

    def helper; end
  end

  def test_public_instance_method_becomes_class_method
    assert_respond_to Fetcher, :fetch
  end

  def test_private_instance_method_does_not_become_class_method
    refute_respond_to Fetcher, :helper
  end

  def test_initialize_does_not_become_class_method
    refute_respond_to Fetcher, :new_initialize
    # `initialize` is special — the framework must not generate a class method for it
    # Class.new is unaffected; we only check that calling .initialize on the class doesn't go through Action's path.
    refute Fetcher.singleton_class.method_defined?(:initialize, false)
  end

  def test_class_method_invokes_instance_method_on_pool
    Fetcher.fetch(21)
    evt = @queue.pop
    assert_instance_of ResultLoadedEvent, evt
    assert_equal 42, evt.value
  end

  def test_each_invocation_creates_new_instance
    klass = Class.new do
      include Thaum::Action

      define_method(:run) do |store|
        store << object_id
      end
    end

    seen = []
    klass.run(seen)
    klass.run(seen)
    assert_equal 2, seen.size
    refute_equal seen[0], seen[1], "actions should not share instances across calls"
  end

  def test_class_method_outside_running_app_raises_clear_error
    Thaum::Action.pool = nil
    error = assert_raises(Thaum::Error) { Fetcher.fetch(21) }
    assert_match(/outside a running/, error.message)
  end

  # --- failures ---

  class Failing
    include Thaum::Action

    def explode(message) = raise(message)
  end

  class FailingInitialize
    include Thaum::Action

    def initialize = raise("bad init")
    def work; end
  end

  def test_failure_on_a_pool_thread_is_logged_with_class_and_method
    log = with_file_log { on_thread_pool { Failing.explode("kaboom") } }

    assert_match(/ERROR  unhandled exception in TestAction::Failing#explode: RuntimeError: kaboom\n    /, log)
  end

  def test_failure_on_a_pool_thread_goes_to_stderr_without_a_log
    err = capture_io { on_thread_pool { Failing.explode("kaboom") } }.last

    assert_match(/unhandled exception in TestAction::Failing#explode: RuntimeError: kaboom/, err)
  end

  def test_failure_in_initialize_is_reported
    err = capture_io { on_thread_pool { FailingInitialize.work } }.last

    assert_match(/unhandled exception in TestAction::FailingInitialize#work: RuntimeError: bad init/, err)
  end

  def test_concurrent_failures_are_logged_as_whole_records
    log = with_file_log { on_thread_pool { 100.times { |i| Failing.explode("boom-#{i}.") } } }

    records = log.split(/^(?=\d\d:\d\d:\d\d)/)
    assert_equal 100, records.size
    assert_equal((0...100).to_a, records.map { |r| r[/RuntimeError: boom-(\d+)\.$/, 1].to_i }.sort)
    assert(records.all? { |r| r.lines.drop(1).any? && r.lines.drop(1).all? { |l| l.start_with?("    ") } })
  end

  def test_emit_with_no_queue_set_is_noop
    Thaum::Action.queue = nil
    # Should not raise
    Fetcher.new.send(:emit, ResultLoadedEvent.new(value: 1))
  end

  private

  # Run the block against a real thread pool, as Thaum.run does, and wait for
  # the Actions it started.
  def on_thread_pool
    pool = Thaum::Action.pool = Concurrent::FixedThreadPool.new(4)
    yield
    pool.shutdown
    assert pool.wait_for_termination(5), "Actions did not finish"
  ensure
    pool&.kill
  end

  # Run the block with a log file active; returns what was logged.
  def with_file_log
    Dir.mktmpdir("thaum-action") do |dir|
      path = File.join(dir, "thaum.log")
      sink = Thaum::Runtime::Session.open_log_sink(path)
      begin
        yield
      ensure
        Thaum::Runtime::Session.close_log_sink(sink)
      end
      File.read(path)
    end
  end
end
