# frozen_string_literal: true

module Thaum
  module Test
    # A Thaum::Action.pool that runs each job at once, on the thread that
    # posts it, so a test sees an Action's events without waiting on threads.
    # The Harness installs one.
    class InlinePool
      # Run the block now. Returns true.
      def post
        yield
        true
      end

      def shutdown = true
      def wait_for_termination(_timeout = nil) = true
      def kill = true
    end
  end
end
