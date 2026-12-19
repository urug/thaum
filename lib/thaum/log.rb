# frozen_string_literal: true

module Thaum
  module Log
    # The currently-active sink for this run, or nil when logging is off.
    # Set by the run loop when `Thaum.run(app, log: path)` is given a path.
    class << self
      attr_accessor :sink

      # Class + message, then each backtrace frame on its own indented line,
      # as one string. Shared by Logger#error and Thaum.safe_invoke so both
      # render exceptions identically.
      def format_exception(error)
        out = "#{error.class}: #{error.message}"
        error.backtrace&.each { |frame| out << "\n    #{frame}" }
        out
      end
    end
  end
end
