# frozen_string_literal: true

module Thaum
  # Deprecated: moved to Rendering::Color. Forwards public constants and
  # methods there, warning once, until 1.0 removes it.
  module Color
    def self.const_missing(name)
      return super unless target.constants.include?(name)

      deprecated.const_get(name)
    end

    def self.method_missing(name, ...)
      return super unless target.respond_to?(name)

      deprecated.public_send(name, ...)
    end

    def self.respond_to_missing?(name, include_private = false)
      target.respond_to?(name) || super
    end

    # In 0.4 this file had no dependencies, so it could be required on its
    # own. Load the rest of thaum on first use, not at require time: thaum.rb
    # requires this file, and requiring it back from here would be circular.
    # The names are fully qualified so a missing one raises NameError instead
    # of re-entering const_missing.
    def self.target
      require_relative "../thaum"
      ::Thaum::Rendering::Color
    end

    def self.deprecated
      ::Thaum.warn_deprecated("Thaum::Color is deprecated, use Thaum::Rendering::Color")
      target
    end
    private_class_method :target, :deprecated
  end
end
