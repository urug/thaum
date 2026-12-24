# frozen_string_literal: true

require "test_helper"
require "minitest/mock"
require "timeout"
require "thaum/test"

# App#on_unmount runs once at shutdown: when Thaum.run is leaving (after a
# quit, a lost input reader, or an exception escaping the loop), before the
# terminal is restored. Only the App's hook runs; the tree is not unmounted.
class TestAppOnUnmount < Minitest::Test
  class CountingApp
    include Thaum::App

    key_mapping escape: :quit

    attr_reader :unmounts, :child

    def initialize(log: [])
      @log = log
      @unmounts = 0
      @child = ChildSigil.new(log:)
    end

    def partition
      vertical { region(height: :fill) { @child } }
    end

    def on_unmount
      @unmounts += 1
      @log << :app_on_unmount
    end
  end

  class ChildSigil
    include Thaum::Sigil

    def initialize(log:) = (@log = log)

    def render(canvas:, theme:); end
    def on_unmount = @log << :child_on_unmount
  end

  class RaisingApp < CountingApp
    def on_unmount
      super
      raise "on_unmount boom"
    end
  end

  class ThemedApp < CountingApp
    def theme = Thaum::Themes[:nord]
  end

  class EmptyOverlay
    include Thaum::Overlay

    def partition
      vertical { region(height: :fill) { nil } }
    end
  end

  # Summons from its on_unmount, from the App itself (by: :app) or through
  # its child Sigil (by: :child), and records what came of it.
  class SummoningApp < CountingApp
    attr_reader :overlay, :summon_result, :block_ran

    def initialize(by:)
      super()
      @by = by
      @overlay = EmptyOverlay.new
      @block_ran = false
    end

    def on_unmount
      super
      summoner = @by == :app ? self : child
      @summon_result = summoner.summon(@overlay) { |_on| @block_ran = true }
    end
  end

  # Schedules from its on_unmount and keeps the Timers it got back.
  class SchedulingApp < CountingApp
    attr_reader :timers

    def on_unmount
      super
      @timers = [after(1) { nil }, every(1) { nil }]
    end
  end

  # Keeps a timer from on_mount and notes, in on_unmount, whether it was
  # still live then.
  class TimedApp < CountingApp
    attr_reader :clock, :live_in_on_unmount

    def on_mount = @clock = every(1) { nil }

    def on_unmount
      super
      @live_in_on_unmount = !clock.cancelled?
    end
  end

  class TimedRaisingApp < TimedApp
    def on_unmount
      super
      raise "on_unmount boom"
    end
  end

  class ExitingApp < CountingApp
    def on_unmount
      super
      exit 3
    end
  end

  # Mapped to a method it doesn't define: mounting it raises at startup,
  # where mapping checks are strict.
  class MisMappedSigil
    include Thaum::Sigil

    key_mapping "x" => :not_defined

    def render(canvas:, theme:); end
  end

  # Its tree mounts after its on_mount, and that mount raises.
  class MisMappedApp < CountingApp
    def partition
      vertical { region(height: :fill) { @mis ||= MisMappedSigil.new } }
    end
  end

  class TimedExitingApp < TimedApp
    def on_unmount
      super
      exit 3
    end
  end

  class MisMappedExitingApp < MisMappedApp
    def on_unmount
      super
      exit 0
    end
  end

  class CountingTerminal < Thaum::Test::FakeTerminal
    def initialize(log)
      super(cols: 20, rows: 5)
      @log = log
    end

    def teardown = @log << :terminal_teardown
  end

  class EIOInput
    def readpartial(_n) = raise(Errno::EIO)
    def wait_readable(_timeout) = true
  end

  class IdleInput
    def readpartial(_n) = sleep
    def wait_readable(_timeout) = false
  end

  def teardown
    Thaum::Action.queue = nil
    Thaum::Action.pool  = nil
  end

  def test_on_unmount_runs_once_when_the_app_quits
    app = CountingApp.new
    Thaum::Test::Harness.run(app, cols: 20, rows: 5) do |h|
      h.key(:escape)
      refute h.running?
    end

    assert_equal 1, app.unmounts
  end

  def test_closing_the_harness_again_does_not_run_on_unmount_again
    app = CountingApp.new
    h = Thaum::Test::Harness.new(app, cols: 20, rows: 5)
    h.key(:escape)
    h.close
    h.close

    assert_equal 1, app.unmounts
  end

  def test_only_the_app_hook_runs_and_the_tree_stays_mounted
    log = []
    app = CountingApp.new(log:)
    Thaum::Test::Harness.run(app, cols: 20, rows: 5) { |h| h.key(:escape) }

    assert_equal [:app_on_unmount], log
    assert app.child.thaum_mounted
  end

  def test_an_on_unmount_that_raises_is_logged_not_raised
    app = RaisingApp.new
    _, err = capture_io do
      Thaum::Test::Harness.run(app, cols: 20, rows: 5) { |h| h.key(:escape) }
    end

    assert_equal 1, app.unmounts
    assert_match(/App#on_unmount/, err)
  end

  def test_a_summon_from_the_apps_on_unmount_opens_nothing_and_warns
    app = SummoningApp.new(by: :app)
    _, err = capture_io do
      Thaum::Test::Harness.run(app, cols: 20, rows: 5) { |h| h.key(:escape) }
    end

    assert_same app.overlay, app.summon_result
    assert_equal [], app.thaum_overlays.map(&:class)
    refute app.block_ran
    assert_nil app.overlay.thaum_app
    assert_match(/EmptyOverlay was not opened: the app is shutting down/, err)
  end

  def test_a_summon_from_a_sigil_during_the_apps_on_unmount_opens_nothing_and_warns
    app = SummoningApp.new(by: :child)
    _, err = capture_io do
      Thaum::Test::Harness.run(app, cols: 20, rows: 5) { |h| h.key(:escape) }
    end

    assert_same app.overlay, app.summon_result
    assert_equal [], app.thaum_overlays.map(&:class)
    refute app.block_ran
    assert_match(/EmptyOverlay was not opened: the app is shutting down/, err)
  end

  def test_after_and_every_from_the_apps_on_unmount_warn_and_return_cancelled_timers
    app = SchedulingApp.new
    _, err = capture_io do
      Thaum::Test::Harness.run(app, cols: 20, rows: 5) { |h| h.key(:escape) }
    end

    assert_equal [true, true], app.timers.map(&:cancelled?)
    assert_match(/SchedulingApp#after scheduled nothing: the app is shutting down/, err)
    assert_match(/SchedulingApp#every scheduled nothing: the app is shutting down/, err)
  end

  def test_the_app_schedules_as_before_while_it_runs
    app = CountingApp.new
    _, err = capture_io do
      Thaum::Test::Harness.run(app, cols: 20, rows: 5) do |h|
        fired = false
        app.after(0.5) { fired = true }
        h.tick(delta: 1.0)
        assert fired
      end
    end

    refute_match(/scheduled nothing/, err)
  end

  def test_the_apps_timers_are_cancelled_after_its_on_unmount
    app = TimedApp.new
    Thaum::Test::Harness.run(app, cols: 20, rows: 5) do |h|
      h.key(:escape)
      refute_predicate app.clock, :cancelled?
    end

    assert app.live_in_on_unmount, "the App's timer was cancelled before its on_unmount ran"
    assert_predicate app.clock, :cancelled?
  end

  def test_the_apps_timers_are_cancelled_even_when_its_on_unmount_raises
    app = TimedRaisingApp.new
    capture_io { Thaum::Test::Harness.run(app, cols: 20, rows: 5) { |h| h.key(:escape) } }

    assert_predicate app.clock, :cancelled?
  end

  def test_on_unmount_runs_when_startup_raises_after_on_mount_ran
    app = MisMappedApp.new
    assert_raises(Thaum::MissingMappedMethodError) { Thaum::Test::Harness.new(app, cols: 20, rows: 5) }

    assert_equal 1, app.unmounts
  end

  def test_an_exit_from_on_unmount_still_restores_the_harness_globals
    prev_strict = Thaum.strict_mappings?
    prev_queue = Thaum::Action.queue
    app = ExitingApp.new
    error = assert_raises(SystemExit) { Thaum::Test::Harness.run(app, cols: 20, rows: 5) { |h| h.key(:escape) } }

    assert_equal 3, error.status
    assert_equal prev_strict, Thaum.strict_mappings?
    assert prev_queue.equal?(Thaum::Action.queue), "Action.queue not restored"
  end

  def test_session_restores_the_terminal_when_on_unmount_exits
    log = []
    error = assert_raises(SystemExit) { run_session(app: ExitingApp.new(log:), log:, input: EIOInput.new) }

    assert_equal 3, error.status
    assert_equal %i[app_on_unmount terminal_teardown], log
  end

  def test_an_exit_from_on_unmount_does_not_replace_an_exception_escaping_the_loop
    log = []
    new_loop = Thaum::Runtime::Loop.method(:new)
    raising_loop = lambda do |**kw|
      new_loop.call(**kw).tap { |rt| rt.define_singleton_method(:run) { raise "loop boom" } }
    end

    error = raised_by do
      Thaum::Runtime::Loop.stub(:new, raising_loop) do
        run_session(app: ExitingApp.new(log:), log:, input: IdleInput.new)
      end
    end

    assert_instance_of RuntimeError, error
    assert_equal "loop boom", error.message
    assert_equal %i[app_on_unmount terminal_teardown], log
  end

  def test_the_apps_timers_are_cancelled_even_when_its_on_unmount_exits
    app = TimedExitingApp.new
    assert_raises(SystemExit) { Thaum::Test::Harness.run(app, cols: 20, rows: 5) { |h| h.key(:escape) } }

    assert_predicate app.clock, :cancelled?
  end

  def test_an_exit_from_on_unmount_does_not_replace_a_failed_assertion_in_the_harness_block
    app = ExitingApp.new
    error = raised_by do
      Thaum::Test::Harness.run(app, cols: 20, rows: 5) { flunk "the test's own failure" }
    end

    assert_instance_of Minitest::Assertion, error
    assert_match(/the test's own failure/, error.message)
    assert_equal 1, app.unmounts
  end

  def test_an_exit_from_on_unmount_does_not_replace_a_failed_harness_start
    app = MisMappedExitingApp.new
    error = raised_by { Thaum::Test::Harness.new(app, cols: 20, rows: 5) }

    assert_instance_of Thaum::MissingMappedMethodError, error
    assert_equal 1, app.unmounts
  end

  def test_an_app_that_never_mounted_does_not_unmount
    app = ThemedApp.new
    assert_raises(Thaum::ThemeOverrideError) { Thaum::Test::Harness.new(app, cols: 20, rows: 5) }

    assert_equal 0, app.unmounts
  end

  def test_session_runs_on_unmount_once_before_restoring_the_terminal_when_input_is_lost
    log = []
    app = CountingApp.new(log:)
    run_session(app:, log:, input: EIOInput.new)

    assert_equal 1, app.unmounts
    assert_equal %i[app_on_unmount terminal_teardown], log
  end

  def test_session_runs_on_unmount_once_when_an_exception_escapes_the_loop
    log = []
    app = CountingApp.new(log:)
    new_loop = Thaum::Runtime::Loop.method(:new)
    raising_loop = lambda do |**kw|
      new_loop.call(**kw).tap { |rt| rt.define_singleton_method(:run) { raise "loop boom" } }
    end

    error = assert_raises(RuntimeError) do
      Thaum::Runtime::Loop.stub(:new, raising_loop) { run_session(app:, log:, input: IdleInput.new) }
    end

    assert_equal "loop boom", error.message
    assert_equal 1, app.unmounts
    assert_equal %i[app_on_unmount terminal_teardown], log
  end

  private

  # The exception the block raised, caught as Exception: a SystemExit that
  # got through assert_raises would end the test run.
  def raised_by
    yield
    nil
  rescue Exception => e # rubocop:disable Lint/RescueException -- the point is which exception wins
    e
  end

  def run_session(app:, log:, input:)
    terminal = CountingTerminal.new(log)
    new_reader = Thaum::Input::Reader.method(:new)
    make_reader = ->(queue:, **) { new_reader.call(input:, queue:) }

    capture_io do
      Thaum::Terminal.stub(:new, terminal) do
        Thaum::Rendering::Renderer.stub(:new, Thaum::Test::CapturingRenderer.new) do
          Thaum::Input::Reader.stub(:new, make_reader) do
            Timeout.timeout(2) { Thaum::Runtime::Session.run(app:, tick: 60) }
          end
        end
      end
    end
  end
end
