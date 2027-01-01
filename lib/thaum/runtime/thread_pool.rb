# frozen_string_literal: true

module Thaum
  module Runtime
    # A fixed set of worker threads taking jobs off one Thread::Queue, where
    # Thaum.run posts Actions. Internal.
    #
    # Its surface is the four methods Thaum calls on Thaum::Action.pool, so a
    # concurrent-ruby executor put there instead keeps working:
    #
    #   - {#post} queues a block; once the pool is shut down it raises
    #     Thaum::Error.
    #   - {#shutdown} takes no more jobs, but lets the queued ones finish.
    #   - {#wait_for_termination} waits for the workers to finish them.
    #   - {#kill} stops the workers, abandoning whatever is queued or running.
    #
    # A job that raises a StandardError doesn't take its worker down. The
    # error is discarded, as concurrent-ruby's pool discards it: an Action
    # reports its own (Thaum.safe_invoke), so reporting here would log it twice.
    class ThreadPool
      def initialize(size)
        raise ArgumentError, "ThreadPool size must be a positive Integer, got #{size.inspect}" unless
          size.is_a?(Integer) && size.positive?

        @jobs    = Thread::Queue.new
        @workers = Array.new(size) { Thread.new { work } }
      end

      # Queue the block for a worker. Returns true.
      def post(&job)
        raise ArgumentError, "ThreadPool#post needs a block" unless job

        @jobs.push(job)
        true
      rescue ClosedQueueError
        # Realistically, an Action started another while Thaum.run was
        # tearing down.
        raise Thaum::Error, "Thaum's thread pool is shut down: a job was posted after Thaum.run began tearing down"
      end

      # Stop taking jobs. Those already queued still run. Returns true.
      def shutdown
        @jobs.close
        true
      end

      # Wait up to +timeout+ seconds (nil: no limit) for the workers to finish
      # what was queued before {#shutdown}. True when they have, false on
      # timeout.
      def wait_for_termination(timeout = nil)
        deadline = timeout && (now + timeout)
        @workers.all? do |worker|
          remaining = deadline && [deadline - now, 0].max
          !worker.join(remaining).nil?
        end
      end

      # Stop the workers now, dropping queued jobs and interrupting running
      # ones. Returns true.
      def kill
        @jobs.close
        @workers.each(&:kill)
        true
      end

      private

      # Worker thread. pop returns nil once the queue is closed and drained.
      def work
        while (job = @jobs.pop)
          begin
            job.call
          rescue StandardError
            nil
          end
        end
      end

      def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
