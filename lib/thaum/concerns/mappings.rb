# frozen_string_literal: true

module Thaum
  module Concerns
    # Class-level `key_mapping` / `event_mapping` declarations. Extended onto
    # each class that includes Sigil, Octagram, App, Overlay or Codex directly,
    # by that mixin's `included` (never included, so it adds no instance
    # methods). A user module that includes a Thaum mixin passes it on itself:
    # `def self.included(base) = base.extend(Thaum::Concerns::Mappings)`.
    # It only records and returns tables; delivery lives elsewhere.
    module Mappings
      # With a hash, records `spec(s) => action` entries. Always returns the
      # merged table: the parent's entries under this class's own.
      def key_mapping(hash = nil)
        thaum_record_key_mapping(hash) if hash
        parent = superclass.respond_to?(:key_mapping) ? superclass.key_mapping : {}
        parent.merge(thaum_own_key_mapping).freeze
      end

      # With a hash, records `EventClass (or Module) => action` entries. Returns this
      # class's entries first, then the parent's.
      def event_mapping(hash = nil)
        thaum_record_event_mapping(hash) if hash
        parent = superclass.respond_to?(:event_mapping) ? superclass.event_mapping : []
        (thaum_own_event_mapping + parent).freeze
      end

      private

      def thaum_own_key_mapping = (@thaum_own_key_mapping ||= {})
      def thaum_own_event_mapping = (@thaum_own_event_mapping ||= [])

      def thaum_record_key_mapping(hash)
        raise KeyMappingError, "key_mapping expects a Hash, got #{hash.inspect}" unless hash.is_a?(Hash)

        entries = hash.flat_map do |specs, action|
          thaum_check_action!(action)
          thaum_check_specs!(specs)
          Array(specs).map { |spec| [Chord.parse(spec), action] }
        end
        seen = thaum_own_key_mapping.dup
        entries.each do |chord, action|
          raise KeyMappingError, "#{chord} is already mapped in #{self}" if seen.key?(chord)

          seen[chord] = action
        end
        thaum_own_key_mapping.replace(seen)
      end

      def thaum_record_event_mapping(hash)
        raise KeyMappingError, "event_mapping expects a Hash, got #{hash.inspect}" unless hash.is_a?(Hash)

        seen = thaum_own_event_mapping.dup
        hash.each do |klass, action|
          unless klass.is_a?(Module)
            raise KeyMappingError,
                  "event_mapping key #{klass.inspect} must be a Class or Module"
          end
          thaum_check_routable!(klass)
          raise KeyMappingError, "#{klass} is already mapped in #{self}" if seen.any? { |k, _| k == klass }

          thaum_check_action!(action)
          seen << [klass, action]
        end
        thaum_own_event_mapping.replace(seen)
      end

      # Array(nil) and Array([]) are both empty: without this the entry
      # would vanish without a word.
      def thaum_check_specs!(specs)
        return unless specs.nil? || specs == []

        raise KeyMappingError, "invalid key spec #{specs.inspect}: #{specs.inspect} names no key. " \
                               "Name one, as in up: :move_up or \"q\" => :quit"
      end

      # Dispatch sends these to their own hooks, never to event_mapping.
      def thaum_check_routable!(klass)
        return unless klass.is_a?(Class)

        hint = if klass <= KeyEvent then "keys go to key_mapping: use key_mapping"
               elsif klass <= MouseEvent then "handle it in on_mouse"
               elsif klass <= PasteEvent then "handle it in on_paste"
               elsif klass <= TickEvent then "handle it in on_tick"
               elsif klass <= ResizeEvent then "handle it in on_resize (on the App)"
               end
        raise KeyMappingError, "#{klass} never reaches event_mapping; #{hint}" if hint
      end

      def thaum_check_action!(action)
        return if action.is_a?(Symbol)

        raise KeyMappingError, "an action must be a Symbol naming an instance method, got #{action.inspect}; " \
                               "name a method: up: :increment, then def increment = …"
      end
    end
  end
end
