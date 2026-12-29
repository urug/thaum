# frozen_string_literal: true

require "concurrent"

module Thaum
  module Test
    # Drives a real app through the real Runtime::Loop with no TTY and no background
    # threads. Push input/ticks/resizes; assert on the rendered Buffer + state.
    class Harness
      # How many of the latest steps a failure report lists.
      REPORTED_STEPS = 50

      # Number of suspends simulated so far (Ctrl-Z, or a :suspend sentinel).
      attr_reader :app, :suspensions
      # One line per input sent so far, oldest first: "key :enter", "resize 40x10".
      attr_reader :steps

      # Yields a Harness and closes it afterwards. A failed Minitest assertion
      # in the block is re-raised with the steps sent so far and the screen
      # appended to its message. Skips and other errors pass through as is.
      def self.run(app, cols: 80, rows: 24)
        harness = new(app, cols:, rows:)
        yield harness
      rescue Exception => e # rubocop:disable Lint/RescueException -- Minitest::Assertion is not a StandardError
        failure = e
        raise unless harness && assertion_failure?(e)

        raise e, "#{e.message}\n\n#{harness.failure_report}", e.backtrace
      ensure
        harness&.close(in_flight: failure)
      end

      def self.assertion_failure?(error)
        defined?(Minitest::Assertion) && error.is_a?(Minitest::Assertion) && !error.is_a?(Minitest::Skip)
      end
      private_class_method :assertion_failure?

      def initialize(app, cols: 80, rows: 24)
        @app   = app
        @queue = Thread::Queue.new
        @time  = 0.0
        @renderer = CapturingRenderer.new
        @suspensions = 0
        @steps = []

        install_action_globals
        @prev_strict_mappings = Thaum.strict_mappings?
        Thaum.thaum_strict_mappings = true

        @runtime = Runtime::Loop.new(
          app:, queue: @queue,
          terminal: (@terminal = FakeTerminal.new(cols:, rows:)),
          # Tick time moves only on #tick, so timers stay deterministic.
          renderer: @renderer, cols:, rows:, clock: -> { @time },
          # Ctrl-Z: resume immediately instead of stopping the test process.
          stop: -> { @suspensions += 1 }
        )
        start_or_close
      end

      # A start that raises returns no harness, so nobody else can close it.
      def start_or_close
        @runtime.start
      rescue Exception => e # rubocop:disable Lint/RescueException -- restore on any raise, then re-raise it
        close(in_flight: e)
        raise
      end
      private :start_or_close

      # Ends the run as Thaum.run does when it returns: the App's on_unmount
      # runs once (if it mounted), then the globals the harness set are put
      # back. Closing again does nothing more. `in_flight` is an exception
      # already on its way out (a failed assertion, a failed start): an exit
      # or Interrupt from on_unmount is then logged rather than replacing it.
      def close(in_flight: nil)
        @runtime&.shutdown(in_flight:)
      ensure
        Thaum.thaum_strict_mappings = @prev_strict_mappings
        Thaum::Action.queue = @prev_action_queue
        Thaum::Action.pool  = @prev_action_pool
      end

      # --- drive ---

      def key(key, ctrl: false, alt: false, shift: false)
        step("key #{key.inspect}#{modifiers(ctrl:, alt:, shift:)}")
        push(KeyEvent.new(key:, ctrl:, alt:, shift:))
      end

      def type(string)
        step("type #{string.inspect}")
        string.each_char { |c| push(KeyEvent.new(key: c, ctrl: false, alt: false, shift: false)) }
        self
      end

      def mouse(action:, button: nil, x: 0, y: 0, ctrl: false, alt: false, shift: false)
        step("mouse #{[action, button].compact.join(' ')} at (#{x}, #{y})#{modifiers(ctrl:, alt:, shift:)}")
        push(MouseEvent.new(action:, button:, abs_x: x, abs_y: y, ctrl:, alt:, shift:))
      end

      def paste(string)
        step("paste #{string.inspect}")
        push(PasteEvent.new(text: string))
      end

      def tick(delta: 0.1)
        @time += delta
        step("tick #{delta} (t=#{@time.round(6)})")
        push(TickEvent.new(time: @time, delta:))
      end

      def resize(cols, rows)
        step("resize #{cols}x#{rows}")
        push(ResizeEvent.new(width: cols, height: rows))
      end

      # --- inspect ---

      def buffer  = @renderer.buffer
      def text    = buffer&.to_text_snapshot
      def frames  = @renderer.frames
      def focused = @app.focused_sigil
      def running? = !@app.quit?
      # Texts the app sent to App#copy_to_clipboard, oldest first.
      def clipboard_writes = @terminal.clipboard_writes

      # The steps sent so far (the latest REPORTED_STEPS) and the current
      # screen, for a failure message.
      def failure_report
        [*step_report, screen_report].join("\n")
      end

      private

      def install_action_globals
        @prev_action_queue = Thaum::Action.queue
        @prev_action_pool  = Thaum::Action.pool
        Thaum::Action.queue = @queue
        Thaum::Action.pool  = Concurrent::ImmediateExecutor.new
      end

      def step(description) = @steps << description

      def step_report
        return ["Steps (0):", "  (none)"] if @steps.empty?

        hidden = [@steps.length - REPORTED_STEPS, 0].max
        lines = ["Steps (#{@steps.length}):"]
        lines << "  (#{hidden} earlier steps not shown)" if hidden.positive?
        @steps.drop(hidden).each.with_index(hidden + 1) { |s, i| lines << "  #{i}. #{s}" }
        lines
      end

      def screen_report
        return "Screen: (nothing rendered)" unless buffer

        "Screen (#{buffer.width}x#{buffer.height}):\n#{text}"
      end

      def modifiers(ctrl:, alt:, shift:)
        { ctrl:, alt:, shift: }.select { |_, on| on }.keys.map { |m| " #{m}" }.join
      end

      def push(event)
        @queue.push(event)
        @runtime.drain
        self
      end
    end
  end
end
