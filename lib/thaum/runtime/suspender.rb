# frozen_string_literal: true

module Thaum
  module Runtime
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
        Thaum.safe_invoke("App#thaum_recompute_modal_rect(resume)") { app.thaum_recompute_modal_rect }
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
      # torn down. A late :resume is a no-op in Loop#process.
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
end
