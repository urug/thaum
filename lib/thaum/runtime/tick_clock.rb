# frozen_string_literal: true

module Thaum
  module Runtime
    # Turns timer firings into TickEvents, at most one outstanding at a time, so
    # ticks can't pile up behind a slow handler. Internal.
    #
    # The timer thread calls {#request}, which queues the clock itself as a "tick
    # due" marker. The main thread pops it and calls {#take}, which builds the
    # TickEvent then, so the delta covers everything since the last tick was
    # processed, including time spent queued or suspended.
    class TickClock
      # The clock a TickEvent's time is read from. Runtime::Loop hands it to
      # the App, so a timer scheduled between ticks knows when it was.
      NOW = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }

      def initialize(queue:)
        @queue       = queue
        @outstanding = Concurrent::AtomicBoolean.new(false)
        @last_tick   = now # main thread only, once the timer is running
      end

      # Timer thread. No-op while a tick is queued or being processed.
      def request
        @queue.push(self) if @outstanding.make_true
      end

      # Main thread. Yields the TickEvent. The next tick can't be queued until
      # the block is done, so input that arrives during a slow on_tick goes first.
      def take
        time = now
        delta = time - @last_tick
        @last_tick = time
        yield TickEvent.new(time:, delta:)
      ensure
        @outstanding.make_false
      end

      private

      def now = NOW.call
    end
  end
end
