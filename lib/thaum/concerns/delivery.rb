# frozen_string_literal: true

module Thaum
  module Concerns
    # Included by App, Sigil and Octagram.
    # Instance side of `key_mapping` / `event_mapping`: looks the event up in
    # the class's tables and calls the mapped method, or `on_key` / `on_event`
    # when nothing is mapped. A mapped method that wants the unmapped behavior
    # calls `on_key(event)` / `on_event(event)` itself.
    #
    # The tables are rebuilt from the class chain on every delivery rather than
    # cached: a class or ancestor can declare more mappings at any time, and the
    # merge of a handful of entries is cheap next to a keypress.
    module Delivery
      # Map an event to this to acknowledge it on purpose and do nothing:
      # `event_mapping Thaum::Tabs::ActivatedEvent => :ignore_event`. That
      # also keeps the App's "unhandled event" warning quiet for it.
      def ignore_event(*) = nil

      # Framework-internal: call the key's mapped method, or `on_key`.
      def thaum_deliver_key(event)
        mapped_method = thaum_key_table[Chord.from_event(event)]
        mapped_method ? thaum_call_mapped_method(mapped_method, event) : on_key(event)
      end

      # Framework-internal: call the mapped method of the most specific entry
      # the event matches (`is_a?`), or `on_event`. Most specific is the key
      # earliest in the event's ancestors; declaration order doesn't matter.
      # For a key both a subclass and its parent map, the subclass's entry
      # wins: the table lists it first, and only the first is kept.
      #
      # A Module extended onto the event answers is_a? but isn't in
      # event.class.ancestors, only in its singleton class's. To keep the
      # is_a? contract it still matches, ranked by the singleton chain (so
      # ahead of the class's own ancestors). The singleton chain is read only
      # then, so an ordinary event never gets a singleton class allocated.
      # A key only an overridden is_a? claims is in neither chain: it ranks
      # after every key that is.
      def thaum_deliver_event(event)
        matches = thaum_reachable_event_entries.select { |klass, _| event.is_a?(klass) }
        chain = thaum_event_ancestors(event, :class)
        chain = thaum_event_ancestors(event, :singleton_class) if matches.any? { |klass, _| !chain.include?(klass) }
        _klass, mapped_method = matches.min_by { |klass, _| chain.index(klass) || chain.size }
        mapped_method ? thaum_call_mapped_method(mapped_method, event) : on_event(event)
      end

      # Framework-internal: every Symbol in this class's key_mapping and
      # event_mapping must name a method this object has (private included),
      # callable with no arguments or with just the event. A missing or
      # uncallable one raises MissingMappedMethodError, naming the class, the
      # chord or event class and the method, when `strict` (startup, the test
      # Harness); otherwise it is logged and the node mounts anyway.
      # `strict` defaults to: the App is starting, or Thaum.strict_mappings?.
      def thaum_check_mapped_methods!(strict: thaum_strict_mapping_check?)
        thaum_missing_mapped_methods.each do |message|
          raise MissingMappedMethodError, message if strict

          Thaum.warn_internal(message, level: :warn)
        end
        nil
      end

      private

      # The class's tables, or none for a class Mappings was never installed
      # on (the object then gets plain on_key / on_event, as before mappings).
      def thaum_key_table = self.class.respond_to?(:key_mapping) ? self.class.key_mapping : {}
      def thaum_event_table = self.class.respond_to?(:event_mapping) ? self.class.event_mapping : []

      def thaum_strict_mapping_check?
        return true if Thaum.strict_mappings?

        app = is_a?(Thaum::App) ? self : thaum_app
        !!app&.thaum_starting?
      end

      # Only entries delivery can reach: every event entry but a parent's for
      # a key its subclass remaps. A key chord's is already replaced in the
      # merged table.
      def thaum_missing_mapped_methods
        bound = thaum_key_table.map { |chord, mapped_method| [chord.spelling, mapped_method] } +
                thaum_reachable_event_entries.map { |klass, mapped_method| [klass.to_s, mapped_method] }
        bound.filter_map do |what, name|
          thaum_mapped_method_problem(name, "#{self.class} maps #{what} to :#{name}, but") if name.is_a?(Symbol)
        end
      end

      # Ancestors of the event's class or singleton class, through Kernel's
      # own method: an event's Data members (`Event.define(:class)`) can
      # override #class and #singleton_class, and ranking mustn't call a
      # payload accessor.
      def thaum_event_ancestors(event, which) = Kernel.instance_method(which).bind_call(event).ancestors

      # The event table with each key once: the first entry for it, which is
      # the subclass's when a subclass remaps a parent's key.
      def thaum_reachable_event_entries = thaum_event_table.uniq(&:first)

      # nil when thaum_call_mapped_method can call the method.
      def thaum_mapped_method_problem(name, prefix)
        return "#{prefix} defines no ##{name} method" unless thaum_defines_method?(name)

        params = thaum_method(name).parameters
        return if thaum_mapped_method_arguments(params)

        "#{prefix} ##{name}(#{thaum_signature(params)}) can't be called that way: " \
          "#{thaum_uncallable_reason(params)}; a mapped method must be callable with no arguments " \
          "or with just the event"
      rescue NameError
        nil # respond_to_missing? without a real method: no parameters to check
      end

      # How delivery calls a method with these Method#parameters: :event (the
      # event as its one positional argument) when it takes a positional,
      # :none (no argument) when it takes none, or nil when it can be called
      # neither way: more than one required positional, or a required keyword.
      def thaum_mapped_method_arguments(params)
        types = params.map(&:first)
        return if types.count(:req) > 1 || types.include?(:keyreq)

        types.intersect?(%i[req opt rest]) ? :event : :none
      end

      # Why thaum_mapped_method_arguments returned nil for these parameters.
      def thaum_uncallable_reason(params)
        keywords = params.filter_map { |type, name| "#{name}:" if type == :keyreq }
        reasons = []
        reasons << "two or more positional arguments" if params.count { |type, _| type == :req } > 1
        if keywords.any?
          reasons << "#{keywords.one? ? 'a required keyword' : 'required keywords'} (#{keywords.join(', ')})"
        end
        "it needs #{reasons.join(' and ')}"
      end

      def thaum_signature(params)
        params.map do |type, name|
          case type
          when :req then name.to_s
          when :opt then "#{name} = …"
          when :rest then "*#{name unless name == :*}"
          when :keyreq then "#{name}:"
          when :key then "#{name}: …"
          when :keyrest then "**#{name unless name == :**}"
          when :block then "&#{name unless name == :&}"
          else type.to_s
          end
        end.join(", ")
      end

      # Kernel's and Object's own privates (open, select, exit, …) answer
      # respond_to?(name, true) but aren't the node's methods: a mapping
      # naming one is a typo, not a choice.
      def thaum_defines_method?(name)
        return false unless respond_to?(name, true)

        ![Kernel, Object, BasicObject].include?(thaum_method(name).owner)
      end

      # Object#method and #__send__, so a node that defines its own #method
      # or #send (a chat input's `send`, a request form's `method`) can still
      # map keys, those two included.
      def thaum_method(name) = Kernel.instance_method(:method).bind_call(self, name)

      def thaum_call_mapped_method(mapped_method, event)
        case thaum_mapped_method_arguments(thaum_method(mapped_method).parameters)
        when :none then __send__(mapped_method)
        else __send__(mapped_method, event)
        end
      end
    end
  end
end
