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
    SPEC = /\A((?:ctrl|alt|shift)\+)*(.+)\z/m
    MODIFIERS_ONLY = /\A(?:(?:ctrl|alt|shift)\+)+\z/
    # Every Symbol the input parser can emit.
    NAMED_KEYS = [
      *Input::Keys::CSI.values, *Input::Keys::TILDE.values, *Input::Keys::SS3.values,
      *Input::GroundKeys::NAMED.values, :escape
    ].uniq.freeze
    # Ctrl combinations the terminal or framework consumes, or that arrive as
    # another key: ^C and ^Z are signals (^Z only with job control), ^I is Tab, ^M and ^J are Enter, ^H is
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
    private_constant :MODIFIERS, :SPEC, :MODIFIERS_ONLY, :NAMED_KEYS, :CTRL_UNREACHABLE, :MODIFIABLE_KEYS,
                     :ALT_GROUND_KEYS, :CTRL_LITERALS

    # Specs that name no key. [] is here so `key_mapping [] => :x` gets the
    # same message, rather than its entry vanishing.
    EMPTY_SPECS = ["", :"", nil, []].freeze
    private_constant :EMPTY_SPECS

    # spec: a Symbol (named key) or String (literal key or chord).
    def self.parse(spec)
      raise KeyMappingError, "invalid key spec #{spec.inspect}: #{empty_problem(spec)}" if EMPTY_SPECS.include?(spec)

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

      tail = SPEC.match(spec)[2] # always matches a non-empty String
      problem = string_problem(spec, tail)
      raise KeyMappingError, "invalid key spec #{spec.inspect}: #{problem}" if problem

      build(spec, tail.length == 1 ? tail : tail.to_sym, modifiers(spec, spec.delete_suffix(tail)))
    end

    # "ctrl+" (modifiers, no key) and "up" (a named key spelled as a String).
    def self.string_problem(spec, tail)
      if MODIFIERS_ONLY.match?(spec)
        "#{spec.inspect} names a modifier but no key; add one, as in \"ctrl+s\""
      elsif tail == spec && NAMED_KEYS.include?(spec.to_sym)
        "a named key is a Symbol: use #{spec}: …"
      end
    end
    private_class_method :parse_string, :string_problem

    def self.empty_problem(spec) = "#{spec.inspect} names no key. Name one, as in up: :move_up or \"q\" => :quit"

    def self.control_character?(char)
      char.ord < Input::GroundKeys::PRINTABLE_START || char.ord == Input::GroundKeys::DEL
    end

    # The terminal never sends a control character as itself: GroundKeys
    # decodes it to a named key or a ctrl chord (ESC starts a sequence, and
    # alone is :escape). Name that spelling, with `mods` added, or say why
    # even that can never arrive.
    def self.control_problem(char, mods)
      spelling = control_spelling(char, mods)
      on = { ctrl: spelling.ctrl, alt: spelling.alt, shift: spelling.shift }.select { |_, set| set }
      reason = spelling.key.is_a?(Symbol) ? named_problem(spelling.key, on) : literal_problem(spelling.key, on)
      spelled = spelling.spelling
      prefix = "a control character arrives as a named key or a ctrl chord"
      return "#{prefix}; as #{spelled} it #{reason}" if reason

      "#{prefix}: use #{entry_hint(spelling)}"
    end

    # The key_mapping entry for `chord`, as the docs write it: `tab: …` for a
    # bare named key, `"ctrl+a" => …` otherwise.
    def self.entry_hint(chord) = chord.spelling.start_with?(":") ? "#{chord.key}: …" : "#{chord.spelling} => …"

    # The chord a control character arrives as, with `mods` added.
    def self.control_spelling(char, mods)
      event = Input::GroundKeys.ascii_key(char.ord)
      base = event ? from_event(event) : new(key: :escape, ctrl: false, alt: false, shift: false)
      new(key: base.key, ctrl: base.ctrl || mods.fetch(:ctrl, false), alt: mods.fetch(:alt, false),
          shift: mods.fetch(:shift, false))
    end

    private_class_method :control_character?, :control_problem, :entry_hint, :control_spelling, :empty_problem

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
      elsif chord_symbol?(name)
        "a chord must be a String: use #{name.inspect} => …"
      elsif miscased_modifier?(name)
        "modifiers are lowercase (#{MODIFIERS.join(', ')})"
      else
        "unknown key #{key.inspect} (or unknown modifier; modifiers are #{MODIFIERS.join(', ')}). " \
          "Named keys: #{NAMED_KEYS.join(', ')}"
      end
    end
    private_class_method :unknown_key_problem

    # `"ctrl+s": :save` (hash shorthand) makes the Symbol :"ctrl+s".
    def self.chord_symbol?(name)
      modifiers = name.split("+", -1)[0...-1]
      modifiers.any? && modifiers.all? { |m| MODIFIERS.include?(m) }
    end

    def self.miscased_modifier?(name) = name.split("+")[0...-1].any? { |m| MODIFIERS.include?(m.downcase) }
    private_class_method :chord_symbol?, :miscased_modifier?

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
      if control_character?(key)
        control_problem(key, mods)
      elsif mods[:shift]
        "can never arrive, shift+#{key} arrives as the shifted character itself " \
          "(shift+a arrives as \"A\"); map that character instead. Shift is only valid with named keys"
      elsif mods[:ctrl]
        reason = ctrl_unreachable(key)
        reason ? "can never arrive, #{reason}" : unlisted_ctrl_problem(key)
      end
    end
    private_class_method :literal_problem

    # ^Z is suspend only with job control; without SIGTSTP (e.g. Windows) the
    # runtime delivers it as an ordinary ctrl+z.
    def self.ctrl_unreachable(key)
      return if key == "z" && !Signal.list.key?("TSTP")

      CTRL_UNREACHABLE[key]
    end
    private_class_method :ctrl_unreachable

    def self.unlisted_ctrl_problem(key)
      return if CTRL_LITERALS.include?(key)

      "can never arrive, terminals never send ctrl with #{key.inspect}; ctrl only combines with a-z, space, " \
        "\\ ] ^ _"
    end
    private_class_method :unlisted_ctrl_problem

    # How a key_mapping writes it, for messages: a bare named key as its
    # Symbol (:up), anything else as its quoted String ("ctrl+s", " ").
    def spelling = key.is_a?(Symbol) && !(ctrl || alt || shift) ? key.inspect : to_s.inspect

    # "ctrl+alt+shift+key" form; round-trips through parse.
    def to_s
      [("ctrl" if ctrl), ("alt" if alt), ("shift" if shift), key.to_s].compact.join("+")
    end
  end
end
