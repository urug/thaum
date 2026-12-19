# frozen_string_literal: true

module Thaum
  module Test
    # Stand-in for Thaum::Terminal in headless tests: no TTY, no escape
    # sequences, reports a fixed size, and records clipboard copies.
    class FakeTerminal
      # Every text passed to copy_to_clipboard, oldest first.
      attr_reader :clipboard_writes

      def initialize(cols:, rows:)
        @cols = cols
        @rows = rows
        @clipboard_writes = []
      end

      def copy_to_clipboard(text) = @clipboard_writes << text.dup.freeze

      def setup = nil
      def teardown = nil
      def size = [@cols, @rows]
    end
  end
end
