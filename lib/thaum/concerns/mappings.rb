# frozen_string_literal: true

module Thaum
  module Concerns
    # Class-level `key_mapping` / `event_mapping` / `focus_group` declarations. Extended onto
    # each class that includes Sigil, Octagram, App, Overlay or Codex directly,
    # by that mixin's `included` (never included, so it adds no instance
    # methods). A user module that includes a Thaum mixin passes it on itself:
    # `def self.included(base) = base.extend(Thaum::Concerns::Mappings)`.
    # It only records declarations and returns them; delivery and focus
    # navigation live elsewhere.
    # Public: extend it from your own module to forward key_mapping; its
    # name is stable.
    module Mappings
      # With a hash, records `spec(s) => :method` entries. Always returns the
      # merged table: the parent's entries under this class's own.
      def key_mapping(hash = nil)
        thaum_record_key_mapping(hash) if hash
        parent = superclass.respond_to?(:key_mapping) ? superclass.key_mapping : {}
        parent.merge(thaum_own_key_mapping).freeze
      end

      # With a hash, records `EventClass (or Module) => :method` entries. Returns this
      # class's entries first, then the parent's. Delivery picks the most
      # specific match, not the first, so the order only says whose entry wins
      # when a subclass and its parent map the same key: the subclass's.
      def event_mapping(hash = nil)
        thaum_record_event_mapping(hash) if hash
        parent = superclass.respond_to?(:event_mapping) ? superclass.event_mapping : []
        (thaum_own_event_mapping + parent).freeze
      end

      # Declares this Octagram class a focus group (one Tab stop, arrow keys
      # inside); `focus_group false` opts a subclass back out. Only an
      # Octagram can be one: an Overlay is its own focus layer.
      def focus_group(enabled = true) # rubocop:disable Style/OptionalBooleanParameter -- the declaration reads `focus_group`
        unless self <= Thaum::Octagram && !(self <= Thaum::Overlay)
          raise ArgumentError, "only an Octagram can be a focus group (#{self} is not one)"
        end
        unless [true, false].include?(enabled)
          raise ArgumentError, "focus_group expects true or false, got #{enabled.inspect}"
        end

        @thaum_focus_group = enabled
      end

      # True when this class, or the nearest superclass that declared,
      # is a focus group; false when none did.
      def focus_group?
        return @thaum_focus_group unless @thaum_focus_group.nil?

        superclass.respond_to?(:focus_group?) ? superclass.focus_group? : false
      end

      private

      def thaum_own_key_mapping = (@thaum_own_key_mapping ||= {})
      def thaum_own_event_mapping = (@thaum_own_event_mapping ||= [])

      def thaum_record_key_mapping(hash)
        raise KeyMappingError, "key_mapping expects a Hash, got #{hash.inspect}" unless hash.is_a?(Hash)

        entries = hash.flat_map do |specs, mapped_method|
          thaum_check_mapped_method!(mapped_method)
          thaum_spec_list(specs).map { |spec| [Chord.parse(spec), mapped_method] }
        end
        seen = thaum_own_key_mapping.dup
        entries.each do |chord, mapped_method|
          raise KeyMappingError, "#{chord.spelling} is already mapped in #{self}" if seen.key?(chord)

          seen[chord] = mapped_method
        end
        thaum_own_key_mapping.replace(seen)
      end

      def thaum_record_event_mapping(hash)
        raise KeyMappingError, "event_mapping expects a Hash, got #{hash.inspect}" unless hash.is_a?(Hash)

        seen = thaum_own_event_mapping.dup
        hash.each do |klass, mapped_method|
          unless klass.is_a?(Module)
            raise KeyMappingError,
                  "event_mapping key #{klass.inspect} must be a Class or Module"
          end
          thaum_check_routable!(klass)
          raise KeyMappingError, "#{klass} is already mapped in #{self}" if seen.any? { |k, _| k == klass }

          thaum_check_mapped_method!(mapped_method)
          seen << [klass, mapped_method]
        end
        thaum_own_event_mapping.replace(seen)
      end

      # An Array of specs, or one spec. nil and [] stay whole so Chord.parse
      # rejects them, rather than the entry vanishing as Array(nil) would.
      def thaum_spec_list(specs) = specs.is_a?(Array) && !specs.empty? ? specs : [specs]

      # Dispatch sends these to their own hooks, never to event_mapping.
      def thaum_check_routable!(klass)
        return unless klass.is_a?(Class)

        hint = if klass <= KeyEvent then "map keys with key_mapping"
               elsif klass <= MouseEvent then "handle it in on_mouse"
               elsif klass <= PasteEvent then "handle it in on_paste"
               elsif klass <= TickEvent then "handle it in on_tick"
               elsif klass <= ResizeEvent then "handle it in on_resize (on the App)"
               end
        raise KeyMappingError, "#{klass} never reaches event_mapping; #{hint}" if hint
      end

      def thaum_check_mapped_method!(mapped_method)
        return if mapped_method.is_a?(Symbol)

        raise KeyMappingError, "a mapped method must be given as a Symbol naming an instance method, " \
                               "got #{mapped_method.inspect}; name a method: up: :increment, then def increment = …"
      end
    end
  end
end
