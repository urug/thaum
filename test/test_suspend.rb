# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require "minitest/mock"

class TestSuspend < Minitest::Test
  # Fake terminal that records setup/teardown calls and reports a configurable size.
  class FakeTerminal
    attr_reader :setup_calls, :teardown_calls
    attr_accessor :size

    def initialize(size: [80, 24])
      @size = size
      @setup_calls = 0
      @teardown_calls = 0
    end

    def setup    = (@setup_calls += 1)
    def teardown = (@teardown_calls += 1)
  end

  class NoopSigil
    include Thaum::Sigil
  end

  class SuspendApp
    include Thaum::App

    attr_reader :partition_rects

    def initialize
      @sigil = NoopSigil.new
      @partition_rects = []
    end

    def partition
      vertical { region(height: :fill) { @sigil } }
    end

    # Capture every repartition for assertions.
    def thaum_run_partition(rect:, collector: nil)
      @partition_rects << rect
      super
    end
  end

  def setup
    @app = SuspendApp.new
    @app.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24))
    @app.thaum_wire_sigils
    @app.thaum_clear_dirty
    @app.partition_rects.clear

    @terminal = FakeTerminal.new(size: [80, 24])
    @queue    = Thread::Queue.new

    # Stash signal traps so we don't leave the test process with weird handlers.
    @prev_tstp = Signal.trap("TSTP", "DEFAULT")
    @prev_cont = Signal.trap("CONT", "DEFAULT")
  end

  def teardown
    Signal.trap("TSTP", @prev_tstp) if @prev_tstp
    Signal.trap("CONT", @prev_cont) if @prev_cont
  end

  # Drive handle_suspend in a background thread so we can simulate the
  # SIGCONT-driven :resume arrival without actually stopping the process.
  # We pre-load :resume into the queue *before* handle_suspend runs; since
  # the trap is reset to DEFAULT we replace Process.kill with a no-op by
  # stubbing it just for this test.
  def run_handle_suspend
    # Stub Process.kill so the test process is not actually stopped.
    kill_calls = []
    Process.singleton_class.send(:alias_method, :__orig_kill, :kill)
    Process.singleton_class.send(:define_method, :kill) do |sig, pid|
      kill_calls << [sig, pid]
      nil
    end

    # Pre-push :resume so the post-kill queue.pop returns immediately.
    @queue.push(:resume)

    cols, rows = Thaum::Runtime::Suspender.suspend(app: @app, terminal: @terminal, queue: @queue)
    [cols, rows, kill_calls]
  ensure
    Process.singleton_class.send(:remove_method, :kill)
    Process.singleton_class.send(:alias_method, :kill, :__orig_kill)
    Process.singleton_class.send(:remove_method, :__orig_kill)
  end

  def test_handle_suspend_tears_terminal_down
    run_handle_suspend
    assert_equal 1, @terminal.teardown_calls
  end

  def test_handle_suspend_kills_self_with_tstp
    _, _, kill_calls = run_handle_suspend
    assert_equal [["TSTP", Process.pid]], kill_calls
  end

  def test_handle_suspend_sets_up_terminal_after_resume
    run_handle_suspend
    assert_equal 1, @terminal.setup_calls
  end

  def test_handle_suspend_tears_down_before_setup
    seq = []
    @terminal.define_singleton_method(:teardown) { seq << :teardown }
    @terminal.define_singleton_method(:setup)    { seq << :setup }
    run_handle_suspend
    assert_equal %i[teardown setup], seq
  end

  def test_handle_suspend_repartitions_with_current_terminal_size
    @terminal.size = [120, 40]
    cols, rows, = run_handle_suspend
    assert_equal 120, cols
    assert_equal 40, rows
    refute_empty @app.partition_rects
    last = @app.partition_rects.last
    assert_equal 120, last.width
    assert_equal 40,  last.height
  end

  # Builds a new Sigil on every partition call (Thaum.app quick-start style).
  class FreshSigilApp
    include Thaum::App

    def partition
      vertical { region(height: :fill) { Thaum::TextInput.new } }
    end
  end

  def test_handle_suspend_mounts_and_focuses_sigils_rebuilt_on_resume
    @app = FreshSigilApp.new
    @app.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24))
    @app.thaum_wire_sigils
    old = @app.thaum_leaf_sigils.first
    @app.thaum_set_initial_focus(old)

    run_handle_suspend

    fresh = @app.thaum_leaf_sigils.first
    refute_same old, fresh
    assert_same @app, fresh.thaum_app
    assert_same fresh, @app.focused_sigil
  end

  def test_handle_suspend_recenters_a_centered_modal_at_the_resumed_size
    @app.show_modal(sigil: NoopSigil.new, width: 20, height: 10)
    @terminal.size = [100, 30]

    run_handle_suspend

    assert_equal (100 - 20) / 2, @app.thaum_modal_rect.x
    assert_equal (30 - 10) / 2, @app.thaum_modal_rect.y
  end

  def test_handle_suspend_marks_app_dirty_for_full_redraw
    refute @app.thaum_dirty?
    run_handle_suspend
    assert @app.thaum_dirty?
  end

  def test_handle_suspend_drains_queue_until_resume_and_returns_the_events
    # Events popped while waiting are handed back for the caller to process.
    key = Thaum::KeyEvent.new(key: "x")
    @queue.push(:something_else)
    @queue.push(key)
    @queue.push(:resume)

    _, _, pending = kill_stub_in_place do
      Thaum::Runtime::Suspender.suspend(app: @app, terminal: @terminal, queue: @queue)
    end

    assert_equal [:something_else, key], pending
    assert_equal 0, @queue.size, "queue should be drained up to and including :resume"
  end

  # Resume re-reads the terminal size, so a ResizeEvent from before the stop
  # is stale; a second Ctrl-Z typed before the stop landed is already
  # satisfied. Neither is replayed.
  def test_drain_drops_stale_resizes_and_repeat_suspend_requests
    key = Thaum::KeyEvent.new(key: "x")
    @queue.push(Thaum::ResizeEvent.new(width: 100, height: 30))
    @queue.push(Thaum::KeyEvent.new(key: "z", ctrl: true))
    @queue.push(key)
    @queue.push(:resume)

    _, _, pending = kill_stub_in_place do
      Thaum::Runtime::Suspender.suspend(app: @app, terminal: @terminal, queue: @queue)
    end

    assert_equal [key], pending
  end

  # Replay stops at quit, like Loop#drain and #run do.
  def test_replay_after_resume_stops_once_the_app_quits
    received = []
    @app.define_singleton_method(:on_key) { |e| received << e }
    runtime = Thaum::Runtime::Loop.new(app: @app, queue: @queue, terminal: @terminal,
                                       renderer: Thaum::Test::CapturingRenderer.new, cols: 80, rows: 24)
    @queue.push(Thaum::KeyEvent.new(key: "c", ctrl: true))
    @queue.push(Thaum::KeyEvent.new(key: "d"))
    @queue.push(:resume)

    kill_stub_in_place { runtime.process(Thaum::KeyEvent.new(key: "z", ctrl: true)) }

    assert @app.quit?
    assert_empty received
  end

  # Raw mode disables ISIG, so Ctrl-Z arrives as a KeyEvent rather than
  # SIGTSTP. The Loop must run the same suspend path as the signal does.
  def test_ctrl_z_key_runs_the_suspend_path
    renderer = Thaum::Test::CapturingRenderer.new
    runtime = Thaum::Runtime::Loop.new(app: @app, queue: @queue, terminal: @terminal,
                                       renderer:, cols: 80, rows: 24)
    @queue.push(:resume)
    kill_calls = []

    kill_stub_in_place(kill_calls) do
      runtime.process(Thaum::KeyEvent.new(key: "z", ctrl: true))
    end

    # The tty would have signalled the whole foreground process group, so a
    # wrapper (make, rake, sh -c) stops too and the shell gets control back.
    assert_equal [["TSTP", 0]], kill_calls
    assert_equal 1, @terminal.teardown_calls
    assert_equal 1, @terminal.setup_calls
    assert_equal 1, renderer.invalidations
    refute @app.thaum_suspend_requested?, "request should be consumed"
    assert_equal 1, renderer.frames, "resume repaints"
  end

  # An external `kill -TSTP <pid>` targeted only us; keep it that way.
  def test_sigtstp_sentinel_stops_only_this_process
    runtime = Thaum::Runtime::Loop.new(app: @app, queue: @queue, terminal: @terminal,
                                       renderer: Thaum::Test::CapturingRenderer.new, cols: 80, rows: 24)
    @queue.push(:resume)
    kill_calls = []
    kill_stub_in_place(kill_calls) { runtime.process(:suspend) }
    assert_equal [["TSTP", Process.pid]], kill_calls
  end

  # SIGTSTP resume repaints at once, like Ctrl-Z, rather than leaving the
  # cleared alt screen blank until the next event arrives.
  def test_sigtstp_sentinel_repaints_on_resume
    renderer = Thaum::Test::CapturingRenderer.new
    runtime = Thaum::Runtime::Loop.new(app: @app, queue: @queue, terminal: @terminal,
                                       renderer:, cols: 80, rows: 24)
    @queue.push(:resume)
    kill_stub_in_place { runtime.process(:suspend) }
    assert_equal 1, renderer.frames, "resume repaints"
  end

  # Events queued around the suspend (an Action result, keys typed just
  # before Ctrl-Z) are delivered after resume, not thrown away. Only stale
  # :suspend / :resume sentinels are dropped.
  def test_events_queued_during_suspend_are_delivered_after_resume
    received = []
    @app.define_singleton_method(:on_event) { |e| received << e }
    runtime = Thaum::Runtime::Loop.new(app: @app, queue: @queue, terminal: @terminal,
                                       renderer: Thaum::Test::CapturingRenderer.new, cols: 80, rows: 24)
    done = FetchDone.new(payload: 1)
    @queue.push(done)
    @queue.push(:suspend)
    @queue.push(:resume)

    kill_stub_in_place { runtime.process(Thaum::KeyEvent.new(key: "z", ctrl: true)) }

    assert_equal [done], received
    assert_equal 0, @queue.size
  end

  FetchDone = Thaum::Event.define(:payload)

  # If the stop itself fails, the terminal still comes back and the TSTP
  # trap is not left at DEFAULT.
  def test_suspend_recovers_when_kill_raises
    marker = proc {}
    Signal.trap("TSTP", marker)
    assert_output(nil, /Suspender.stop_process: Errno::EPERM/) do
      Process.stub(:kill, ->(*) { raise Errno::EPERM }) do
        Thaum::Runtime::Suspender.suspend(app: @app, terminal: @terminal, queue: @queue)
      end
    end
    assert_equal 1, @terminal.setup_calls
    assert_same marker, Signal.trap("TSTP", "DEFAULT")
  end

  # In an orphaned process group (no job-control shell above us) the kernel
  # discards SIGTSTP, so no SIGCONT and no :resume ever arrive. kill(2) to
  # self returns only after any stop has ended, so suspend must not wait
  # forever with the terminal torn down.
  def test_suspend_returns_when_the_stop_is_discarded
    worker = Thread.new do
      kill_stub_in_place { Thaum::Runtime::Suspender.suspend(app: @app, terminal: @terminal, queue: @queue) }
    end
    finished = worker.join(5)
    worker.kill unless finished
    assert finished, "suspend hung waiting for a :resume that never comes"
    assert_equal 1, @terminal.setup_calls
  end

  # Windows: no TSTP/CONT, and Signal.trap would raise ArgumentError.
  def test_install_suspend_traps_is_a_no_op_without_job_control
    trapped = []
    Signal.stub(:list, Signal.list.except("TSTP", "CONT")) do
      Signal.stub(:trap, ->(sig, *) { trapped << sig }) do
        assert_equal({}, Thaum::Runtime::Session.install_suspend_traps(queue: @queue))
      end
    end
    assert_empty trapped
  end

  def test_install_suspend_traps_pushes_resume_on_sigcont
    # SIGCONT is harmless to deliver to ourselves (we're not stopped), so we
    # use it to prove install_suspend_traps wires a queue-push handler.
    # TSTP can't be tested this way without actually stopping the process.
    Thaum::Runtime::Session.install_suspend_traps(queue: @queue)
    Process.kill("CONT", Process.pid)

    msg = @queue.pop(timeout: 1)
    assert_equal :resume, msg
  end

  private

  # Helper: stub Process.kill to a no-op for the duration of the block.
  def kill_stub_in_place(calls = [])
    Process.singleton_class.send(:alias_method, :__orig_kill, :kill)
    Process.singleton_class.send(:define_method, :kill) do |sig, pid|
      calls << [sig, pid]
      nil
    end
    yield
  ensure
    Process.singleton_class.send(:remove_method, :kill)
    Process.singleton_class.send(:alias_method, :kill, :__orig_kill)
    Process.singleton_class.send(:remove_method, :__orig_kill)
  end
end
