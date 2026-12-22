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

      # An event as the App's "unhandled event" warning shows it: its class and
      # each field's shape, never the text inside. That warning goes to the log
      # file, and events carry what the user typed or copied (TextArea,
      # unmasked TextInput) or the app's own rows and nodes. Numbers, Symbols,
      # booleans and nil are shown as-is; a String, Array or Hash as its class
      # and size; anything else as its class. A masked field shows [masked].
      def event_shape(event)
        return class_label(event) unless event.is_a?(Data) || event.is_a?(Struct)

        fields = event.to_h
        return class_label(event) if fields.empty?

        masked = event.respond_to?(:masked?) && event.masked?
        shown  = fields.map { |name, value| "#{name}: #{masked ? '[masked]' : value_shape(value)}" }
        "#{class_label(event)} (#{shown.join(', ')})"
      end

      private

      def value_shape(value)
        case value
        when Numeric, Symbol, true, false, nil then value.inspect
        when String, Array, Hash then "#{value.class}[#{value.size}]"
        else class_label(value)
        end
      end

      # An anonymous class (Data.define inline) has no name; its inspect
      # still tells one from another.
      def class_label(object) = object.class.name || object.class.inspect
    end
  end
end
