# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "thaum/test"

class TestAction < Minitest::Test
  ResultLoadedEvent = Thaum::Event.define(:value)

  def setup
    @queue = Thread::Queue.new
    @prev_queue = Thaum::Action.queue
    @prev_pool  = Thaum::Action.pool
    Thaum::Action.queue = @queue
    Thaum::Action.pool  = Thaum::Test::InlinePool.new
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

  class InlinePrivate
    include Thaum::Action

    # Same as `private def helper`: the method is public when method_added
    # sees it, and only then made private.
    def helper(store) = store << :ran
    private :helper

    def guarded(store) = store << :ran
    protected :guarded
  end

  def test_method_made_private_after_definition_raises_no_method_error_and_runs_nothing
    seen = []
    error = assert_raises(NoMethodError) { InlinePrivate.helper(seen) }

    assert_match(/private method 'helper' called for class TestAction::InlinePrivate/, error.message)
    assert_equal :helper, error.name
    assert_empty seen
  end

  def test_method_made_protected_after_definition_raises_no_method_error_and_runs_nothing
    seen = []
    error = assert_raises(NoMethodError) { InlinePrivate.guarded(seen) }

    assert_match(/protected method 'guarded' called for class TestAction::InlinePrivate/, error.message)
    assert_empty seen
  end

  def test_method_named_like_a_class_method_is_not_promoted
    posted = counting_pool
    klass = nil
    err = capture_io do
      klass = Class.new do
        include Thaum::Action

        attr_reader :name

        def hash = 1
      end
    end.last

    assert_nil klass.name
    assert_kind_of Integer, klass.hash
    assert_empty posted
    assert_match(/#name is not run as an Action: Class#name already exists/, err)
    assert_match(/#hash is not run as an Action: Class#hash already exists/, err)
  end

  def test_public_to_s_does_not_flood_the_pool
    posted = counting_pool
    klass = nil
    capture_io do
      klass = Class.new do
        include Thaum::Action

        def to_s = "instance"
      end
    end

    assert_match(/\A#<Class:/, klass.to_s)
    assert_empty posted
  end

  class CustomLabel
    include Thaum::Action

    def self.to_s = "custom to_s"

    def explode(message) = raise(message)
  end

  def test_failure_label_uses_the_module_name_not_its_to_s
    err = capture_io { CustomLabel.explode("kaboom") }.last

    assert_match(/unhandled exception in TestAction::CustomLabel#explode: RuntimeError: kaboom/, err)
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

  # Install a pool that runs nothing and records each job posted to it.
  def counting_pool
    posted = []
    pool = Object.new
    pool.define_singleton_method(:post) { |&job| posted << job }
    Thaum::Action.pool = pool
    posted
  end

  # Run the block against a real thread pool, as Thaum.run does, and wait for
  # the Actions it started.
  def on_thread_pool
    pool = Thaum::Action.pool = Thaum::Runtime::ThreadPool.new(4)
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
