# frozen_string_literal: true

module Thaum
  Theme = Data.define(
    :bg, :fg, :accent, :border, :dim,
    :selection, :selection_fg, :pressed, :hover,
    :input_bg, :bar_bg,
    :success_fg, :warning_fg, :error_fg, :info_fg,
    :muted_fg, :disabled_fg,
    :bar_fg,
    :match_fg
  ) do
    # The semantic fields are optional, so a theme names only the colors it
    # cares about. Each defaults off an earlier required field, chosen to be
    # safe and legible. bar_fg is the text color on bar_bg (StatusBar,
    # inactive Tabs); built-in themes leave it at fg unless fg is too faint
    # on bar_bg. match_fg, the color of the characters a filter matched
    # (Select's filter: true), defaults to accent.
    #
    # A Theme is a resolved palette: the defaults are copied in here, once,
    # and every token holds a color. #with changes only the tokens it
    # names, so theme.with(fg: x) keeps the old bar_fg; pass bar_fg: too if
    # it should follow. This keeps to_h, ==, inspect and pattern matching
    # showing the colors a theme draws with.
    def initialize(
      bg:, fg:, accent:, border:, dim:,
      selection:, selection_fg:, pressed:,
      input_bg:, bar_bg:,
      hover: selection,
      success_fg: accent, warning_fg: accent, error_fg: accent, info_fg: accent,
      muted_fg: dim, disabled_fg: dim,
      bar_fg: fg,
      match_fg: accent
    )
      super
    end

    # The token names, in declaration order: the same list as Data's
    # members, under the name the rest of Thaum uses for them.
    def self.tokens = members

    # Colors a Sigil takes as an option (Spacer bg:, LogView style:) are
    # either a token, a Symbol naming one of the theme's colors (:error_fg, :bar_bg), or a
    # raw color: a "#rrggbb" String or a ["#rrggbb", ansi_name] pair. A
    # Symbol there is always a token. Canvas, Style and Color have no theme,
    # so a Symbol there is still an ANSI color name (:red).
    #
    # Check the option when the Sigil is built, so a typo raises once, and
    # resolve it in render, so a theme switched at runtime takes effect.
    def self.token?(value) = value.is_a?(Symbol) && tokens.include?(value)

    # Returns value, or raises ArgumentError naming the option (name:,
    # e.g. "Spacer bg:") when it is neither a token, a raw color nor nil.
    def self.check_color!(value, name:)
      return value if value.nil? || token?(value) || raw_color?(value)

      raise ArgumentError,
            "#{name} must be a Theme token (#{tokens.join(', ')}) or a color " \
            "(\"#rrggbb\" or [\"#rrggbb\", ansi_name]), got #{value.inspect}"
    end

    def self.raw_color?(value)
      case value
      when String then Rendering::Color.hex?(value)
      when Array
        hex, fallback = value
        value.size == 2 && Rendering::Color.hex?(hex) &&
          (Rendering::Color::ANSI_16.key?(fallback) || fallback == :default)
      else false
      end
    end
    private_class_method :raw_color?

    # The color a token names in this theme; anything else, unchanged.
    def resolve(color) = Theme.token?(color) ? public_send(color) : color
  end
end
