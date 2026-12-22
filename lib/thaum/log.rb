# frozen_string_literal: true

module Thaum
  module Log
    # The currently-active sink for this run, or nil when logging is off.
    # Set by the run loop when `Thaum.run(app, log: path)` is given a path.
    # A quoted literal in an exception message: "..." as Ruby's inspect
    # writes it, or '...' opened at the start of a word (so "can't" is not
    # one).
    QUOTED = /"(?:[^"\\]|\\.)*"|(?<!\w)'[^']*'/
    private_constant :QUOTED

    class << self
      attr_accessor :sink

      # Class + message, then each backtrace frame on its own indented line,
      # as one string. Shared by Logger#error, Thaum.safe_invoke and the
      # input reader.
      #
      # +redact: true+ (Thaum's own warnings) turns each quoted literal in the
      # message into String[length]: Ruby's built-in errors quote the value
      # that failed (Integer("..."), fetch, JSON.parse), and that value is
      # often what the user typed. A NameError (NoMethodError included) keeps
      # its message, which names a method and a class, never a value. Text
      # interpolated without quotes (raise "bad #{x}") is not caught.
      # Logger#error doesn't redact: an app logging its own exception gets it
      # as raised.
      def format_exception(error, redact: false)
        out = "#{error.class}: #{redact ? redacted_message(error) : error.message}"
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

      def redacted_message(error)
        return error.message if error.is_a?(NameError)

        error.message.gsub(QUOTED) { |quoted| "String[#{unquoted_length(quoted)}]" }
      end

      # The value's length, not its escaped form's: "a\nb" is 3.
      def unquoted_length(quoted)
        quoted.start_with?('"') ? quoted.undump.length : quoted.length - 2
      rescue RuntimeError
        quoted.length - 2
      end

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
