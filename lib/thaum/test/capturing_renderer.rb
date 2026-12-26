# frozen_string_literal: true

module Thaum
  module Test
    # Stand-in for Rendering::Renderer: instead of emitting ANSI to a stream,
    # keeps the last painted Buffer for assertions and counts frames.
    class CapturingRenderer
      attr_reader :buffer, :frames, :invalidations

      def initialize
        @buffer = nil
        @frames = 0
        @invalidations = 0
      end

      def invalidate
        @invalidations += 1
      end

      def present(buffer)
        @buffer = buffer
        @frames += 1
      end
    end
  end
end
