# frozen_string_literal: true

module Thaum
  module Concerns
    # Class-level `key_mapping` / `event_mapping` declarations. Extended onto
    # Sigil, Octagram and App classes (never included, so it adds no instance
    # methods). It only records and returns tables; delivery lives elsewhere.
    module Mappings
      # Framework-internal, called from each Thaum mixin's `included`: extend
      # `base` with Mappings and `class_methods` when it is a Class. When it
      # is a Module (a user's module that includes Sigil, say), Ruby will not
      # run the mixin's `included` for the classes that include *that*
      # module, so give it a hook that installs on whatever includes it,
      # transitively. The module itself gets none of the class methods.
      # `check`, if given, runs first on every class or module reached.
      def self.thaum_install(base, *class_methods, &check)
        check&.call(base)
        return [self, *class_methods].each { |mod| base.extend(mod) } if base.is_a?(Class)

        # Prepended, so it runs even when the module defines its own
        # `included` without calling super.
        base.singleton_class.prepend(thaum_install_hook(class_methods, check))
      end

      def self.thaum_install_hook(class_methods, check)
        Module.new do
          define_method(:included) do |includer|
            super(includer)
            Mappings.thaum_install(includer, *class_methods, &check)
          end
          private :included
        end
      end
      private_class_method :thaum_install_hook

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
          raise KeyMappingError, "#{klass} is already mapped in #{self}" if seen.any? { |k, _| k == klass }

          thaum_check_action!(action)
          seen << [klass, action]
        end
        thaum_own_event_mapping.replace(seen)
      end

      def thaum_check_action!(action)
        case action
        when Symbol then nil
        when Proc
          return if action.arity.between?(-2, 1)

          raise KeyMappingError, "mapped proc must accept 0 or 1 arguments (arity #{action.arity})"
        else
          raise KeyMappingError, "action must be a Symbol or Proc, got #{action.inspect}"
        end
      end
    end
  end
end
