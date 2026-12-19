# frozen_string_literal: true

require "concurrent"

module Thaum
  # Keep a renamed constant reachable by its old name until 1.0. Internal:
  # for Thaum's own renames, not part of the public API.
  #
  #   module Thaum
  #     module Rendering
  #       # Rendering::FG_BASE was renamed to Rendering::Color::FG_BASE.
  #       Thaum.deprecate_renamed_constant(self, :FG_BASE, to: "Thaum::Rendering::Color::FG_BASE")
  #     end
  #   end
  #
  # Declare it in the module that held the old name. The old name returns
  # the new constant itself: a renamed value is the same object, and after
  # Thaum.deprecate_renamed_constant(Thaum, :Color, to: "Thaum::Rendering::Color")
  # Thaum::Color is Thaum::Rendering::Color, with its methods, nested
  # constants and identity. Each use calls warn_deprecated, which
  # logs once per process (to the log sink when there is one). Nothing is
  # memoized with const_set, so Thaum::Test.reset_deprecation_warnings makes
  # it warn again.
  #
  # +to:+ is a full path, resolved from the top level at each use, not when
  # declared: the new constant's file may load after the declaration. Using
  # the old name before that file has defined it raises NameError. The old
  # name is not a real constant: defined? and const_defined? don't see it.
  #
  # Subclasses of a host class reach the old name too. Classes that include
  # a host module don't: const_missing runs on the includer, which the hook
  # never sees. For a constant in a mixin, assign a plain alias instead.
  def self.deprecate_renamed_constant(host, old_name, to:)
    RenamedConstants.register(host, old_name.to_sym, to.to_s)
  end

  module RenamedConstants
    RENAMES = Concurrent::Map.new
    IN_FLIGHT = :thaum_renamed_constants_in_flight

    # Raised when an old name's path leads back to it.
    class Cycle < NameError; end

    # Prepended to each host's singleton class, so a host's own
    # const_missing, if it has one, still sees every other name. A subclass
    # inherits the hook, so the lookup walks its ancestors to find the host.
    module Hook
      def const_missing(name)
        host = ancestors.find { |mod| RENAMES[mod]&.key?(name) }
        return super unless host

        RenamedConstants.resolve(host, name, RENAMES[host][name])
      end
    end

    def self.register(host, old_name, new_path)
      raise ArgumentError, "#{label(host, old_name)} is still defined" if supplied?(host, old_name)

      RENAMES.compute_if_absent(host) { Concurrent::Map.new }[old_name] = new_path
      host.singleton_class.prepend(Hook)
      nil
    end

    def self.resolve(host, old_name, new_path)
      old = label(host, old_name)
      target = guarded([host, old_name], old, new_path) do
        Object.const_get(new_path)
      rescue NameError => e
        raise unless missing_segment?(e, new_path)

        raise NameError.new("#{old} was renamed to #{new_path}, which is not defined yet (#{e.message})", old_name)
      end
      Thaum.warn_deprecated("#{old} is deprecated, use #{new_path}")
      target
    end

    # Two old names that point at each other would otherwise recurse until
    # the stack overflows. Fiber-local, like the constant lookup it guards.
    def self.guarded(key, old, new_path)
      in_flight = (Thread.current[IN_FLIGHT] ||= {})
      raise Cycle.new("#{old} resolves back to itself through #{new_path}", key.last) if in_flight[key]

      in_flight[key] = true
      begin
        yield
      ensure
        in_flight.delete(key)
      end
    end

    # Whether host::name finds a constant already, in the host or anything it
    # inherits or includes. Object and above don't count: Host::String never
    # reaches the top-level String.
    def self.supplied?(host, name)
      host.ancestors.take_while { |mod| mod != Object }.any? { |mod| mod.const_defined?(name, false) }
    end

    # Only a plain NameError for a segment of the path means the target
    # isn't defined. Anything else (a Cycle, a NoMethodError, a typo inside
    # an autoloaded file) is the real error and passes through unchanged.
    def self.missing_segment?(error, new_path)
      error.instance_of?(NameError) && new_path.split("::").include?(error.name.to_s)
    end

    def self.label(host, name) = "#{host.name || host.inspect}::#{name}"
    private_class_method :guarded, :supplied?, :missing_segment?, :label
  end
  private_constant :RenamedConstants
end
