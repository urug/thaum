# frozen_string_literal: true

module Thaum
  module Runtime
    # One Thaum.run, from setup to teardown: opens the log sink, builds the
    # terminal, queue, renderer, thread pool and tick task, installs the
    # signal traps, then hands them to a Loop and runs it. Tears everything
    # down again in a guarded order when the Loop returns or raises.
    module Session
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

        runtime = Loop.new(app:, queue:, terminal:, renderer:, cols:, rows:)
        runtime.start

        input_reader = Input::Reader.new(input: $stdin, queue: queue)
        input_reader.start
        tick_task.execute

        runtime.run
      rescue Exception => e # rubocop:disable Lint/RescueException -- kept so App#on_unmount can't replace it
        in_flight = e
        raise
      ensure
        shutdown_then_teardown(runtime:, in_flight:, sink:,
                               teardown: { terminal:, prev_traps:, tick_task:, input_reader:, pool: })
      end

      # App#on_unmount first, so it still has the terminal (and the Action
      # queue); a hang there delays the restore, the one step teardown
      # otherwise puts ahead of everything. Teardown runs whatever on_unmount
      # raises; an exception already on its way out of run wins over it (see
      # Loop#shutdown).
      def shutdown_then_teardown(runtime:, in_flight:, sink:, teardown:)
        runtime&.shutdown(in_flight:)
      ensure
        teardown(**teardown)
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
  end
end
