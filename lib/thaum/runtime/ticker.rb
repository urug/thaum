# frozen_string_literal: true

module Thaum
  module Runtime
    # Calls its block on its own thread every +interval+ seconds until shut
    # down, where Thaum.run requests ticks. Internal.
    #
    # The interval is a fixed delay after each call returns, not a fixed rate,
    # and the first call comes one interval after {#execute}, not at once. The
    # wait between calls is a pop with a timeout on a stop queue, so
    # {#shutdown} wakes it at once instead of waiting out the interval or
    # killing the thread.
    #
    # Whatever the block raises is discarded and the ticking goes on, so the
    # thread never dies holding an exception for {#shutdown}'s join to re-raise.
    class Ticker
      STOP = :stop
      private_constant :STOP

      # How long {#shutdown} waits for a call in progress to return.
      SHUTDOWN_JOIN = 1

      def initialize(interval:, &task)
        raise ArgumentError, "Ticker needs a block" unless task
        # pop(timeout: 0) returns at once, so zero would spin; nil would never tick.
        raise ArgumentError, "tick interval must be a positive number, got #{interval.inspect}" unless
          interval.is_a?(Numeric) && interval.positive?

        @interval = interval
        @task     = task
        @stop     = Thread::Queue.new
        @thread   = nil
      end

      # Start the thread. Returns self.
      def execute
        @thread ||= Thread.new { run }
        self
      end

      # Stop ticking: no call starts after this returns, unless one still in
      # progress has outlasted SHUTDOWN_JOIN. Returns true.
      def shutdown
        @stop.push(STOP)
        @thread&.join(SHUTDOWN_JOIN)
        true
      end

      private

      # Ticker thread. pop returns nil on timeout, and STOP once shut down.
      def run
        until @stop.pop(timeout: @interval)
          begin
            @task.call
          rescue Exception # rubocop:disable Lint/RescueException -- see the class comment
            nil
          end
        end
      end
    end
  end
end
