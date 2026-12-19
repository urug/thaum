# frozen_string_literal: true

module Thaum
  # Deprecated: moved to Rendering::Color. Forwards public constants and
  # methods there, warning once, until 1.0 removes it.
  module Color
    def self.const_missing(name)
      return super unless Rendering::Color.constants.include?(name)

      Thaum.warn_deprecated("Thaum::Color is deprecated, use Thaum::Rendering::Color")
      Rendering::Color.const_get(name)
    end

    def self.method_missing(name, ...)
      return super unless Rendering::Color.respond_to?(name)

      Thaum.warn_deprecated("Thaum::Color is deprecated, use Thaum::Rendering::Color")
      Rendering::Color.public_send(name, ...)
    end

    def self.respond_to_missing?(name, include_private = false)
      Rendering::Color.respond_to?(name) || super
    end
  end
end
