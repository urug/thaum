# frozen_string_literal: true

module Thaum
  module Test
    # Drives a real app through the real Runtime with no TTY and no background
    # threads. Push input/ticks/resizes; assert on the rendered Buffer + state.
    class Harness
      # Number of suspends simulated so far (Ctrl-Z, or a :suspend sentinel).
      attr_reader :app, :suspensions

      def self.run(app, cols: 80, rows: 24)
        harness = new(app, cols:, rows:)
        yield harness
      ensure
        harness&.close
      end

      def initialize(app, cols: 80, rows: 24)
        @app   = app
        @queue = Thread::Queue.new
        @time  = 0.0
        @renderer = CapturingRenderer.new
        @suspensions = 0

        @prev_action_queue = Thaum::Action.queue
        @prev_action_pool  = Thaum::Action.pool
        Thaum::Action.queue = @queue
        Thaum::Action.pool  = Concurrent::ImmediateExecutor.new

        @runtime = Runtime.new(
          app:, queue: @queue,
          terminal: (@terminal = FakeTerminal.new(cols:, rows:)),
          renderer: @renderer, cols:, rows:,
          # Ctrl-Z: resume immediately instead of stopping the test process.
          stop: -> { @suspensions += 1 }
        )
        @runtime.start
      end

      def close
        Thaum::Action.queue = @prev_action_queue
        Thaum::Action.pool  = @prev_action_pool
      end

      # --- drive ---

      def key(key, ctrl: false, alt: false, shift: false)
        push(KeyEvent.new(key:, ctrl:, alt:, shift:))
      end

      def type(string)
        string.each_char { |c| key(c) }
        self
      end

      def mouse(action:, button: nil, x: 0, y: 0, ctrl: false, alt: false, shift: false)
        push(MouseEvent.new(action:, button:, abs_x: x, abs_y: y, ctrl:, alt:, shift:))
      end

      def paste(string) = push(PasteEvent.new(text: string))

      def tick(delta: 0.1)
        @time += delta
        push(TickEvent.new(time: @time, delta:))
      end

      def resize(cols, rows) = push(ResizeEvent.new(width: cols, height: rows))

      # --- inspect ---

      def buffer  = @renderer.buffer
      def text    = buffer&.to_text_snapshot
      def frames  = @renderer.frames
      def focused = @app.focused_sigil
      def running? = !@app.quit?
      # Texts the app sent to App#copy_to_clipboard, oldest first.
      def clipboard_writes = @terminal.clipboard_writes

      private

      def push(event)
        @queue.push(event)
        @runtime.drain
        self
      end
    end
  end
end
