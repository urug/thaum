# frozen_string_literal: true

module Thaum
  module Runtime
    # Owns the live loop mechanics: mount, per-event processing, a frame when dirty.
    # Built with real collaborators by Session.run and with fakes by
    # Thaum::Test::Harness. Holds the current terminal size.
    class Loop
      # stop: is passed through to Suspender.suspend (nil = really stop).
      # clock: tick time now, the clock each TickEvent's time is read from.
      def initialize(app:, queue:, terminal:, renderer:, cols:, rows:, stop: nil, clock: TickClock::NOW)
        @app      = app
        @clock    = clock
        @stop     = stop
        @queue    = queue
        @terminal = terminal
        @renderer = renderer
        @cols     = cols
        @rows     = rows
      end

      # Mount pass + initial paint. Does not touch the terminal device or traps.
      # The calling thread becomes the App's main thread.
      def start
        claim_main_thread
        @app.thaum_check_theme_not_overridden!
        @app.thaum_terminal = @terminal
        @app.thaum_run_partition(rect: Rect.new(x: 0, y: 0, width: @cols, height: @rows))
        @app.thaum_wire_sigils
        @app.thaum_validate_focus_order_tree
        Panel::JoinCheck.validate(@app)
        @app.thaum_open_toaster
        @app.thaum_check_mapped_methods!(strict: true)
        nodes = []
        Tree.walk(@app) { |n| nodes << n if n.is_a?(Sigil) || n.is_a?(Octagram) }
        @app.thaum_first_mount { mount_app(nodes) }
        @app.thaum_after_first_mount
        seed_focus
        # The first paint draws everything, so a frame requested during
        # startup (opening the toaster, an on_mount) is already done.
        @app.thaum_clear_dirty
        paint
      end

      # One event-loop iteration's worth of work.
      def process(event)
        return if event == :resume
        # The input reader died: no key, Ctrl-C included, can arrive any more.
        return @app.quit if event == Input::Reader::INPUT_LOST
        return event.take { |tick| process(tick) } if event.is_a?(TickClock)

        handle(event)
        # Both suspend paths repaint on resume (Terminal#setup cleared the screen).
        paint_if_dirty
      end

      # Process every queued event without blocking; stop when empty or quit.
      def drain
        process(@queue.pop(true)) until @app.quit? || @queue.empty?
      rescue ThreadError
        nil
      end

      # Production blocking loop: block on the queue until the app quits.
      def run
        process(@queue.pop) until @app.quit?
      end

      # The App's on_unmount, once, if start got as far as its on_mount.
      # Called when the run is over, however it ended (Session.run's ensure,
      # Harness#close). Only the App's hook runs: the tree and any open
      # Overlays stay mounted, since quitting ends nothing in them. A summon,
      # or the App's after / every, from then on schedules or opens nothing,
      # and the App's timers are cancelled once on_unmount returns.
      #
      # A StandardError from on_unmount is logged. Anything else (an exit, an
      # Interrupt) propagates, unless `in_flight`, an exception already on its
      # way out of the run, is given: that one must win, so the later one is
      # logged instead.
      def shutdown(in_flight: nil)
        return unless @mounted && !@shut_down

        @shut_down = true
        @app.thaum_begin_shutdown
        unmount_app(in_flight)
      end

      private

      # The calling thread is the App's main thread, and the clock its tick
      # time is read from is this Loop's.
      def claim_main_thread
        @app.thaum_main_thread = Thread.current
        @app.thaum_clock = @clock
      end

      def handle(event)
        if event == :suspend
          suspend(group: false)
        else
          resize(event) if event.is_a?(ResizeEvent)
          Dispatch.from_queue(app: @app, event:)
          # Ctrl-Z: Dispatch only sets the flag (it has no queue or terminal).
          suspend(group: true) if @app.thaum_suspend_requested?
        end
      end

      def unmount_app(in_flight)
        Thaum.safe_invoke("App#on_unmount") { @app.on_unmount }
      rescue Exception => e # rubocop:disable Lint/RescueException -- exit and Interrupt included
        raise unless in_flight

        Thaum.warn_internal("#{e.class} from App#on_unmount dropped: #{in_flight.class} was already propagating",
                            level: :error)
      ensure
        # After on_unmount, as Lifecycle.unmount does for a node, so one that
        # skips super or raises (an exit included) leaves no live timer behind.
        @app.thaum_cancel_timers
      end

      def mount_app(nodes)
        @app.thaum_awaiting_mount(nodes) do
          # Set first, so a start that raises once on_mount has begun (a
          # strict mapping check in the tree it mounts) still gets on_unmount.
          @mounted = true
          @app.thaum_start_timers
          Thaum.safe_invoke("App#on_mount") { @app.on_mount }
          # An on_mount may repartition: nodes it removes are skipped, and the
          # ones it adds were mounted by that repartition.
          Tree.walk_mounted(@app) do |node|
            @app.thaum_mount_node(node) if node.is_a?(Sigil) || node.is_a?(Octagram)
          end
        end
      end

      # Focus the App's initial_focus unless App#on_mount already chose one,
      # or an overlay summoned at startup holds the keyboard: the App's
      # layer gets it when that overlay ends.
      def seed_focus
        return if @app.focused_sigil
        return unless @app.thaum_keyboard_root.equal?(@app)

        first = Thaum.safe_invoke("App#initial_focus") { @app.initial_focus }
        return unless first

        @app.thaum_set_initial_focus(first)
        Thaum.safe_invoke("#{first.class}#on_focus") { first.on_focus }
      end

      # Shared by SIGTSTP (the :suspend sentinel) and Ctrl-Z (App flag).
      # Events that queued up while suspended are processed afterwards.
      def suspend(group:)
        @app.thaum_clear_suspend_request
        @cols, @rows, pending =
          Suspender.suspend(app: @app, terminal: @terminal, queue: @queue, stop: @stop, group:)
        # Terminal#setup re-entered the alt screen, which cleared it.
        @renderer.invalidate
        pending.each do |event|
          break if @app.quit?

          process(event)
        end
      end

      def resize(event)
        @cols = event.width
        @rows = event.height
        Thaum.safe_invoke("App#repartition") do
          @app.repartition(rect: Rect.new(x: 0, y: 0, width: @cols, height: @rows))
        end
      end

      def paint_if_dirty
        return unless @app.thaum_dirty?

        @app.thaum_clear_dirty
        Thaum.safe_invoke("render") { paint }
      end

      def paint
        Painter.paint(app: @app, renderer: @renderer, cols: @cols, rows: @rows)
      end
    end
  end
end
