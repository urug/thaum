# frozen_string_literal: true

# Requires host.rb first, the way a moved file needs its old home, then uses
# the old name before the new constant exists. That early use is what sent
# PR #74's hand-written Thaum::Color forwarder into infinite recursion.
require_relative "host"

module RenamedFixture
  EARLY = begin
    OldHome
  rescue NameError => e
    e
  end

  module Moved
    module Home
      ANSWER = 42
    end
  end
end
