# frozen_string_literal: true

module Thaum
  # Mixin that turns a plain class into a background "action".
  #
  # Including this module promotes every *public* instance method into a
  # class method (see {ClassMethods#method_added}). Calling that class method
  # schedules the work on the run loop's background thread pool:
  #
  #   - A fresh instance is built with an argless `new`, so Actions must not
  #     require constructor arguments.
  #   - The method runs fire-and-forget; its return value is discarded.
  #   - An exception it raises is reported like a handler's (Thaum.safe_invoke:
  #     the log when active, else stderr); the caller never sees it.
  #   - Use {#emit} to push results back to the run loop as events.
  #   - Calling a promoted method outside a running Thaum app (no pool) raises
  #     {Thaum::Error}.
  #   - A method made private or protected after it is defined
  #     (`private def helper`, `private :helper`) raises NoMethodError when
  #     called on the class, as an ordinary private method would.
  #   - A method whose name `Class` already has as a public method (`name`,
  #     `to_s`, `hash`, ...) is not promoted: Thaum warns, and the class keeps
  #     its own.
  module Action
    class << self
      attr_accessor :queue, :pool
    end

    def self.included(base)
      base.extend(ClassMethods)
    end

    def emit(event)
      Thaum::Action.queue&.push(event)
    end

    # Helpers for the promoted class methods. They live here, not on the
    # Action class, where a promoted method of the same name would shadow them.
    module Promotion
      # The class's own name (or #<Class:...> when anonymous), read through
      # Module#to_s so the Action's methods can't intercept it.
      def self.label(klass)
        Module.instance_method(:to_s).bind_call(klass)
      end

      # `private def helper` makes helper private only after method_added has
      # promoted it, so visibility is checked on each call.
      def self.check_public(klass, name)
        return if klass.public_method_defined?(name)

        kind = if klass.private_method_defined?(name) then "private"
               elsif klass.protected_method_defined?(name) then "protected"
               else "undefined"
               end
        raise NoMethodError.new("#{kind} method '#{name}' called for class #{label(klass)}", name, receiver: klass)
      end

      def self.pool
        Thaum::Action.pool or
          raise Thaum::Error, "Thaum::Action method called outside a running Thaum app (no thread pool available)"
      end

      def self.warn_not_promoted(klass, name)
        Thaum.warn_internal("#{label(klass)}##{name} is not run as an Action: Class##{name} already exists",
                            level: :warn)
      end
    end
    private_constant :Promotion

    module ClassMethods
      def method_added(name)
        super
        return if name == :initialize
        return unless public_method_defined?(name)
        return if singleton_class.method_defined?(name, false)
        return Promotion.warn_not_promoted(self, name) if Class.method_defined?(name)

        define_singleton_method(name) do |*args, **kwargs|
          Promotion.check_public(self, name)
          pool = Promotion.pool
          label = "#{Promotion.label(self)}##{name}"
          # Guarded inside the task: the pool itself discards exceptions.
          pool.post do
            Thaum.safe_invoke(label) { new.public_send(name, *args, **kwargs) }
          end
        end
      end
    end
  end
end
