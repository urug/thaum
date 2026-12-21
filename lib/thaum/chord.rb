# frozen_string_literal: true

module Thaum
  # A key plus modifiers, normalized so a chord parsed from a declaration
  # ("ctrl+s") equals the chord built from the KeyEvent the terminal sends.
  # Value equality makes it usable as a Hash key.
  #
  #   Chord.parse(:up)          # named key
  #   Chord.parse("/")          # one-character String: that literal key
  #   Chord.parse("ctrl+s")     # longer String: modifiers + key
  #   Chord.from_event(event)   # at dispatch time
  #
  # Specs the terminal can never deliver as written raise KeyMappingError at
  # parse time rather than silently never firing.
  class Chord < Data.define(:key, :ctrl, :alt, :shift)
    MODIFIERS = %w[ctrl alt shift].freeze
    SPEC = /\A((?:ctrl|alt|shift)\+)*(.+)\z/
    # Every Symbol the input parser can emit.
    NAMED_KEYS = [
      *Input::Keys::CSI.values, *Input::Keys::TILDE.values, *Input::Keys::SS3.values,
      *Input::GroundKeys::NAMED.values, :escape
    ].uniq.freeze
    # Ctrl combinations the terminal or framework consumes, or that arrive as
    # another key: ^C and ^Z are signals, ^I is Tab, ^M and ^J are Enter, ^H is
    # Backspace, ^[ is Escape.
    CTRL_UNREACHABLE = {
      "c" => "the terminal/framework intercepts it (interrupt)",
      "z" => "the terminal/framework intercepts it (suspend)",
      "i" => "the terminal sends it as :tab",
      "m" => "the terminal sends it as :enter",
      "j" => "the terminal sends it as :enter",
      "h" => "the terminal sends it as :backspace",
      "[" => "the terminal sends it as :escape"
    }.freeze
    private_constant :MODIFIERS, :SPEC, :NAMED_KEYS, :CTRL_UNREACHABLE

    # spec: a Symbol (named key) or String (literal key or chord).
    def self.parse(spec)
      case spec
      when Symbol then build(spec, spec, {})
      when String then parse_string(spec)
      else raise KeyMappingError, "invalid key spec #{spec.inspect}: expected a Symbol or String"
      end
    end

    def self.from_event(event)
      new(key: event.key, ctrl: event.ctrl ? true : false, alt: event.alt ? true : false,
          shift: event.shift ? true : false)
    end

    def self.parse_string(spec)
      return build(spec, spec, {}) if spec.length == 1

      tail = (SPEC.match(spec) or raise KeyMappingError, "invalid key spec #{spec.inspect}: empty")[2]
      build(spec, tail.length == 1 ? tail : tail.to_sym, modifiers(spec, spec.delete_suffix(tail)))
    end
    private_class_method :parse_string

    def self.modifiers(spec, prefix)
      names = prefix.split("+")
      dup = names.find { |m| names.count(m) > 1 }
      raise KeyMappingError, "invalid key spec #{spec.inspect}: duplicate modifier #{dup.inspect}" if dup

      names.to_h { |m| [m.to_sym, true] }
    end
    private_class_method :modifiers

    def self.build(spec, key, mods)
      if key.is_a?(Symbol)
        check_named(spec, key)
      elsif mods[:ctrl]
        key = key.downcase if key.match?(/\A[A-Za-z]\z/)
        check_ctrl(spec, key)
      elsif mods[:shift]
        raise_shifted_literal(spec, key)
      end
      new(key: key, ctrl: mods.fetch(:ctrl, false), alt: mods.fetch(:alt, false), shift: mods.fetch(:shift, false))
    end
    private_class_method :build

    def self.check_named(spec, key)
      return if NAMED_KEYS.include?(key)

      raise KeyMappingError, "invalid key spec #{spec.inspect}: unknown key #{key.inspect} " \
                             "(or unknown modifier; modifiers are #{MODIFIERS.join(', ')}). " \
                             "Named keys: #{NAMED_KEYS.join(', ')}"
    end
    private_class_method :check_named

    def self.check_ctrl(spec, key)
      reason = CTRL_UNREACHABLE[key] or return
      raise KeyMappingError, "invalid key spec #{spec.inspect}: can never arrive, #{reason}"
    end
    private_class_method :check_ctrl

    def self.raise_shifted_literal(spec, key)
      raise KeyMappingError,
            "invalid key spec #{spec.inspect}: shift+#{key} arrives as #{key.upcase.inspect}; " \
            "map #{key.upcase.inspect} instead (shift is only valid with named keys, e.g. \"shift+tab\")"
    end
    private_class_method :raise_shifted_literal

    # "ctrl+alt+shift+key" form; round-trips through parse.
    def to_s
      [("ctrl" if ctrl), ("alt" if alt), ("shift" if shift), key.to_s].compact.join("+")
    end
  end
end
