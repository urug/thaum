# frozen_string_literal: true

module Thaum
  # Owns the main run loop: terminal setup, the event queue, mount/draw
  # pass, suspend/resume choreography, and graceful teardown.
  module RunLoop
    module_function

    # Startup entry point. Blocks until app.quit is called. Returns nil.
    def run(app:, tick: 0.1, threads: 4, log: nil)
      sink       = open_log_sink(log)
      terminal   = Terminal.new
      queue      = Thread::Queue.new
      capability = Rendering::Color.detect(ENV)
      warn "[Thaum] color not supported, rendering without color" if capability == :none
      renderer   = Rendering::Renderer.new(capability: capability)
      pool       = Concurrent::FixedThreadPool.new(threads)
      tick_task  = build_tick_task(queue:, interval: tick)

      Thaum::Action.queue = queue
      Thaum::Action.pool  = pool

      prev_traps = install_traps(queue:, terminal:)
      terminal.setup
      cols, rows = terminal.size

      runtime = Runtime.new(app:, queue:, terminal:, renderer:, cols:, rows:)
      runtime.start

      input_reader = Input::Reader.new(input: $stdin, queue: queue)
      input_reader.start
      tick_task.execute

      runtime.run
    ensure
      teardown(terminal:, prev_traps:, tick_task:, input_reader:, pool:)
      close_log_sink(sink)
    end

    # Undo everything run set up. The terminal goes first so a slow or failing
    # step after it (reader join, pool drain) can't leave the user's shell in
    # raw mode; the host's signal handlers come back next so a CLI that keeps
    # running after Thaum.run gets Ctrl-Z and resize back. Each step is guarded
    # so one failure doesn't skip the rest. The log sink is closed by the
    # caller afterwards, so failures here still reach it.
    def teardown(terminal:, prev_traps:, tick_task:, input_reader:, pool:)
      Thaum.safe_invoke("Terminal#teardown") { terminal&.teardown }
      Thaum.safe_invoke("RunLoop.restore_traps") { restore_traps(prev_traps) }
      Thaum.safe_invoke("tick task shutdown") { tick_task&.shutdown }
      Thaum.safe_invoke("Input::Reader#stop") { input_reader&.stop }
      Thaum.safe_invoke("pool shutdown") { shutdown_pool(pool:) }
      Thaum::Action.queue = nil
      Thaum::Action.pool  = nil
    end

    # Open the log sink and make it the active sink for the run. Returns nil
    # (logging off) when no path is given. A bad path raises here — before
    # terminal.setup, so it's a clean pre-raw-mode failure.
    def open_log_sink(log)
      return nil if log.nil?

      sink = Log::FileSink.new(log).open
      Log.sink = sink
    end

    # Deactivate the sink, then close it. In that order because an Action that
    # outlived the pool shutdown may still fail: a closed sink drops what it is
    # given, while no sink sends it to stderr. No-op when nil (logging was off).
    def close_log_sink(sink)
      return if sink.nil?

      Log.sink = nil
      sink.close
    end

    def build_tick_task(queue:, interval:)
      clock = TickClock.new(queue:)
      Concurrent::TimerTask.new(execution_interval: interval) { clock.request }
    end

    # Install the run's signal traps. Returns the handlers they replaced, as
    # { signal => handler }, for restore_traps.
    def install_traps(queue:, terminal:)
      install_resize_trap(queue:, terminal:).merge(install_suspend_traps(queue:))
    end

    # Put back the handlers install_traps replaced. No-op when nil (setup
    # failed before traps were installed).
    def restore_traps(prev_traps)
      prev_traps&.each { |sig, handler| Signal.trap(sig, handler) }
    end

    # Push a ResizeEvent on SIGWINCH.
    def install_resize_trap(queue:, terminal:)
      prev = Signal.trap("WINCH") do
        w, h = terminal.size
        begin
          queue.push(ResizeEvent.new(width: w, height: h))
        rescue ClosedQueueError
          nil
        end
      end
      { "WINCH" => prev }
    end

    # Push :suspend / :resume sentinels onto the main queue from signal
    # handlers. The actual suspend dance happens in Suspender so the signal
    # handler stays minimal (signal-handler context has tight restrictions).
    # No-op without job control (e.g. Windows has neither signal).
    def install_suspend_traps(queue:)
      return {} unless Signal.list.key?("TSTP")

      prev_tstp = Signal.trap("TSTP") do
        queue.push(:suspend)
      rescue ClosedQueueError
        nil
      end
      prev_cont = Signal.trap("CONT") do
        queue.push(:resume)
      rescue ClosedQueueError
        nil
      end
      { "TSTP" => prev_tstp, "CONT" => prev_cont }
    end

    def shutdown_pool(pool:)
      return unless pool

      pool.shutdown
      pool.wait_for_termination(1) || pool.kill
    end
  end

  # Suspends the app: tear the terminal down, actually stop the process,
  # then on resume re-setup, repartition with current size, and force a
  # re-render. Internal — not delivered to App handlers per the spec.
  module Suspender
    module_function

    RESUME_TIMEOUT = 0.5

    # group: true (Ctrl-Z) stops the whole process group, as the tty would
    # with ISIG on; false (an external SIGTSTP) stops only this process.
    # stop: replaces the real stop-and-wait (stop_process). The test Harness
    # passes one so a Ctrl-Z there doesn't stop the test runner.
    #
    # Returns [cols, rows, pending]: pending holds the events that were
    # queued while waiting for :resume, for the caller to process.
    def suspend(app:, terminal:, queue:, stop: nil, group: false)
      Thaum.safe_invoke("Terminal#teardown(suspend)") { terminal.teardown }

      pending = []
      Thaum.safe_invoke("Suspender.stop_process") do
        stop ? stop.call : pending = stop_process(queue:, group:)
      end

      Thaum.safe_invoke("Terminal#setup(resume)") { terminal.setup }
      cols, rows = terminal.size
      Thaum.safe_invoke("App#repartition(resume)") do
        app.repartition(rect: Rect.new(x: 0, y: 0, width: cols, height: rows))
      end
      Thaum.safe_invoke("App#recompute_modal_rect(resume)") { app.recompute_modal_rect }
      app.request_render
      [cols, rows, pending]
    end

    def stop_process(queue:, group: false)
      # Reset TSTP to default so the kill actually stops us.
      prev_tstp = Signal.trap("TSTP", "DEFAULT")
      begin
        Process.kill("TSTP", group ? 0 : Process.pid)
        # ── process is stopped here; resumes when shell sends SIGCONT ──
      ensure
        Signal.trap("TSTP", prev_tstp)
      end

      drain_until_resume(queue:)
    end

    # kill(2) to ourselves returns only once any stop has ended, so the
    # CONT trap's :resume is due almost at once. When the stop was discarded
    # (orphaned process group, no job-control shell) no :resume ever comes,
    # so give up after RESUME_TIMEOUT rather than hang with the terminal
    # torn down. A late :resume is a no-op in Runtime#process.
    #
    # Returns the events popped while waiting (Action results, keys typed
    # just before the stop) so they are delivered rather than lost. Dropped:
    # stale :suspend sentinels and repeat Ctrl-Z presses (this suspend
    # already answered them), and ResizeEvents (resume re-reads the size).
    # A TickClock must be kept: no tick is queued again until it is taken.
    def drain_until_resume(queue:, timeout: RESUME_TIMEOUT)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
      kept = []
      loop do
        left = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
        msg = queue.pop(timeout: [left, 0].max)
        break if msg.nil? || msg == :resume

        kept << msg unless stale_during_suspend?(msg)
      end
      kept
    end

    def stale_during_suspend?(msg)
      msg == :suspend || msg.is_a?(ResizeEvent) || Dispatch.suspend_shortcut?(msg)
    end
  end
end
