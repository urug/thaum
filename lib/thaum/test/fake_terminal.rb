# frozen_string_literal: true

module Thaum
  module Test
    # Stand-in for Thaum::Terminal in headless tests: no TTY, no escape
    # sequences, reports a fixed size.
    class FakeTerminal
      def initialize(cols:, rows:)
        @cols = cols
        @rows = rows
      end

      def setup = nil
      def teardown = nil
      def size = [@cols, @rows]
    end
  end
end
