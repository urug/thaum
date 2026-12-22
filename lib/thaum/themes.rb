# frozen_string_literal: true

module Thaum
  # The themes an app can pick by name: the built-ins, one file each under
  # themes/, and any the app registers.
  #
  #   Thaum::Themes.register(
  #     my_dark: { bg: "#101010", fg: "#e0e0e0", ... }
  #   )
  #   def theme = Thaum::Themes[:my_dark]
  module Themes
    REQUIRED_KEYS = Theme.tokens.freeze

    CONTRAST_RULES = [
      [:fg, :bg, 4.0],
      [:bar_fg, :bar_bg, 4.0],
      [:selection_fg, :selection, 4.3],
      [:accent, :bg, 2.5],
      [:match_fg, :bg, 2.5],
      [:muted_fg, :bg, 2.0],
      [:disabled_fg, :bg, 1.5]
    ].freeze

    # Writers swap in a new frozen Hash under the lock, so readers never
    # need it: each read sees one whole registry.
    @registry = {}.freeze
    @built_in = [].freeze
    @lock = Mutex.new

    # Registers each name: value pair. A value is a Hash of colors, as
    # Theme.new takes them (String keys are fine, for a palette read from
    # YAML or JSON), or a built Theme. Every theme is checked against
    # CONTRAST_RULES before any is registered, so a call that raises
    # registers none of its themes. A name that is already registered,
    # a built-in's included, raises ArgumentError.
    #
    # Returns the registered themes, by name.
    def self.register(**themes)
      built = themes.to_h { |name, value| [name.to_sym, build_theme(name.to_sym, value)] }
      built.each { |name, theme| validate_theme!(name: name, theme: theme) }

      @lock.synchronize do
        taken = built.keys & @registry.keys
        raise ArgumentError, "theme #{taken.first.inspect} is already registered" unless taken.empty?

        @registry = @registry.merge(built).freeze
      end
      built
    end

    def self.[](name)
      @registry.fetch(name) do
        raise ArgumentError, "unknown theme #{name.inspect} (known: #{names.join(", ")})"
      end
    end

    # Registered names: the built-ins alphabetically, then the app's in the
    # order it registered them.
    def self.names = @registry.keys

    # Every registered theme, by name, as of this call: a frozen Hash that
    # later registrations don't change.
    def self.to_h = @registry

    def self.build_theme(name, value)
      case value
      when Theme then value
      when Hash
        begin
          Theme.new(**value.transform_keys(&:to_sym))
        rescue ArgumentError => e
          raise ArgumentError, "theme #{name.inspect}: #{e.message}"
        end
      else
        raise ArgumentError,
              "theme #{name.inspect} must be a Hash of colors or a Thaum::Theme, got #{value.inspect}"
      end
    end

    def self.validate_theme!(name:, theme:)
      missing = REQUIRED_KEYS.select { |key| theme.public_send(key).nil? }
      raise ArgumentError, "theme #{name} is missing keys: #{missing.join(', ')}" unless missing.empty?

      CONTRAST_RULES.each do |fg_key, bg_key, min|
        fg = theme.public_send(fg_key)
        bg = theme.public_send(bg_key)
        next unless Rendering::Color.hex?(fg) && Rendering::Color.hex?(bg)

        ratio = Rendering::Color.contrast_ratio(hex_a: fg, hex_b: bg)
        next if ratio >= min

        raise ArgumentError,
              format("theme %s contrast too low for %s/%s: %.2f < %.1f", name, fg_key, bg_key, ratio, min)
      end

      true
    end

    # Removes a theme the app registered, as a test that registers one does
    # in its teardown. A name not registered is ignored; a built-in raises
    # ArgumentError.
    def self.unregister(name)
      raise ArgumentError, "theme #{name.inspect} is built in" if @built_in.include?(name)

      @lock.synchronize { @registry = @registry.except(name).freeze }
      nil
    end

    private_class_method :build_theme, :validate_theme!

    Dir.glob("*.rb", base: File.join(__dir__, "themes")).sort.each do |file|
      require_relative "themes/#{file}"
    end
    @built_in = names.freeze

    DEFAULT = self[:catppuccin_mocha]
  end
end
