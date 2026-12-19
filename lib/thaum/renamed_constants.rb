# frozen_string_literal: true

require "concurrent"

module Thaum
  # Keep a renamed constant reachable by its old name until 1.0. Internal:
  # for Thaum's own renames, not part of the public API.
  #
  #   module Thaum
  #     deprecate_renamed_constant self, :Color, to: "Thaum::Rendering::Color"
  #   end
  #
  # Thaum::Color then returns Thaum::Rendering::Color itself, so a renamed
  # module or class keeps its methods, nested constants and identity, and a
  # renamed value is the same object. Each use calls warn_deprecated, which
  # logs once per process (to the log sink when there is one). Nothing is
  # memoized with const_set, so Thaum::Test.reset_deprecation_warnings makes
  # it warn again.
  #
  # +to:+ is a full path, resolved from the top level at each use, not when
  # declared: the new constant's file may load after the declaration. Using
  # the old name before that file has defined it raises NameError. The old
  # name is not a real constant: defined? and const_defined? don't see it.
  def self.deprecate_renamed_constant(host, old_name, to:)
    RenamedConstants.register(host, old_name.to_sym, to.to_s)
  end

  module RenamedConstants
    RENAMES = Concurrent::Map.new
    IN_FLIGHT = :thaum_renamed_constants_in_flight

    # Prepended to each host's singleton class, so a host's own
    # const_missing, if it has one, still sees every other name.
    module Hook
      def const_missing(name)
        new_path = RENAMES[self]&.[](name)
        return super unless new_path

        RenamedConstants.resolve(self, name, new_path)
      end
    end

    def self.register(host, old_name, new_path)
      raise ArgumentError, "#{label(host, old_name)} is still defined" if host.const_defined?(old_name, false)

      RENAMES.compute_if_absent(host) { Concurrent::Map.new }[old_name] = new_path
      host.singleton_class.prepend(Hook)
      nil
    end

    def self.resolve(host, old_name, new_path)
      old = label(host, old_name)
      target = begin
        Object.const_get(new_path)
      rescue NameError => e
        raise NameError.new("#{old} was renamed to #{new_path}, which is not defined yet (#{e.message})", old_name)
      end
      Thaum.warn_deprecated("#{old} is deprecated, use #{new_path}")
      target
    end

    def self.label(host, name) = "#{host.name || host.inspect}::#{name}"
    private_class_method :label
  end
  private_constant :RenamedConstants
end
