# frozen_string_literal: true

# Opt-in headless test support: require "thaum/test".
require "concurrent"
require_relative "test/fake_terminal"
require_relative "test/capturing_renderer"
require_relative "test/harness"

module Thaum
  module Test
    # Forget which deprecations have warned, so the next use warns again.
    def self.reset_deprecation_warnings
      DEPRECATIONS_WARNED.clear
    end
  end
end
