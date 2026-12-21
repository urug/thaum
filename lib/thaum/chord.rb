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
    # Named keys the parser reports with modifiers: only CSI sequences carry
    # a modifier parameter (\e[1;5A, \e[3;2~, \e[1;2P).
    MODIFIABLE_KEYS = [
      *Input::Keys::CSI.values, *Input::Keys::TILDE.values, *Input::Keys::CSI_MODIFIED.values
    ].uniq.freeze
    # Named keys Alt can prefix through the ground-key path (ESC + byte).
    ALT_GROUND_KEYS = Input::GroundKeys::NAMED.values.uniq.freeze
    # Literals GroundKeys reports with ctrl: NUL (space), ^A-^Z, and ^\ ^] ^^ ^_.
    CTRL_LITERALS = [
      " ",
      *(Input::GroundKeys::CTRL_START..Input::GroundKeys::CTRL_END).map { |b| (b + 96).chr },
      *(Input::GroundKeys::CTRL_PUNCT_START..Input::GroundKeys::CTRL_PUNCT_END).map { |b| (b + 64).chr }
    ].freeze
    private_constant :MODIFIERS, :SPEC, :NAMED_KEYS, :CTRL_UNREACHABLE, :MODIFIABLE_KEYS,
                     :ALT_GROUND_KEYS, :CTRL_LITERALS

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
      key = key.downcase if mods[:ctrl] && key.is_a?(String) && key.match?(/\A[A-Za-z]\z/)
      reason = key.is_a?(Symbol) ? named_problem(key, mods) : literal_problem(key, mods)
      raise KeyMappingError, "invalid key spec #{spec.inspect}: #{reason}" if reason

      new(key: key, ctrl: mods.fetch(:ctrl, false), alt: mods.fetch(:alt, false), shift: mods.fetch(:shift, false))
    end
    private_class_method :build

    def self.named_problem(key, mods)
      return unknown_key_problem(key, mods) unless NAMED_KEYS.include?(key)
      return if mods.empty? || MODIFIABLE_KEYS.include?(key) || modified_ground_key?(key, mods)

      "can never arrive, the terminal does not report #{mods.keys.join('+')}+#{key}. Modified keys that " \
        "arrive: #{MODIFIABLE_KEYS.join(', ')} with any modifier; alt+#{ALT_GROUND_KEYS.join(', alt+')}; " \
        "shift+tab, alt+shift+tab"
    end
    private_class_method :named_problem

    # The likely slips first: `q: :quit` (hash shorthand makes a Symbol),
    # :space for " ", and "Ctrl+s".
    def self.unknown_key_problem(key, mods)
      name = key.to_s
      if name.length == 1
        "a single character must be a String: use #{name.inspect} => …"
      elsif key == :space
        space_problem(mods)
      elsif name.split("+")[0...-1].any? { |m| MODIFIERS.include?(m.downcase) }
        "modifiers are lowercase (#{MODIFIERS.join(', ')})"
      else
        "unknown key #{key.inspect} (or unknown modifier; modifiers are #{MODIFIERS.join(', ')}). " \
          "Named keys: #{NAMED_KEYS.join(', ')}"
      end
    end
    private_class_method :unknown_key_problem

    def self.space_problem(mods)
      reason = literal_problem(" ", mods)
      return "the space key is the literal \" \"; with #{mods.keys.join('+')} it #{reason}" if reason

      spelled = new(key: " ", **MODIFIERS.to_h { |m| [m.to_sym, mods.fetch(m.to_sym, false)] }).to_s
      "the space key is the literal \" \": use #{spelled.inspect}"
    end
    private_class_method :space_problem

    # alt+enter/tab/backspace (ESC prefix) and shift+tab (\e[Z), which Alt
    # can prefix too (\e\e[Z); nothing more.
    def self.modified_ground_key?(key, mods)
      return ALT_GROUND_KEYS.include?(key) if mods.keys == [:alt]

      key == :tab && mods[:shift] && !mods[:ctrl]
    end
    private_class_method :modified_ground_key?

    def self.literal_problem(key, mods)
      if mods[:shift]
        "can never arrive, shift+#{key} arrives as the shifted character itself " \
          "(shift+a arrives as \"A\"); map that character instead. Shift is only valid with named keys"
      elsif mods[:ctrl]
        CTRL_UNREACHABLE[key] ? "can never arrive, #{CTRL_UNREACHABLE[key]}" : unlisted_ctrl_problem(key)
      end
    end
    private_class_method :literal_problem

    def self.unlisted_ctrl_problem(key)
      return if CTRL_LITERALS.include?(key)

      "can never arrive, terminals send ctrl+#{key} only for a-z, space, \\ ] ^ _"
    end
    private_class_method :unlisted_ctrl_problem

    # "ctrl+alt+shift+key" form; round-trips through parse.
    def to_s
      [("ctrl" if ctrl), ("alt" if alt), ("shift" if shift), key.to_s].compact.join("+")
    end
  end
end
