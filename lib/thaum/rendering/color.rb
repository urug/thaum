# frozen_string_literal: true

module Thaum
  module Rendering
    # Capability detection and color-to-escape mapping with degradation
    # (truecolor → 256 → 16 → none).
    module Color
      HEX_COLOR_PATTERN = /\A#[0-9a-fA-F]{6}\z/

      # 16 ANSI color RGB approximations (VGA palette) and their SGR codes
      # for foreground. Background = fg + 10. Bright = (90 or 100) base.
      ANSI_16 = {
        black: { rgb: [0, 0, 0], fg: 30, bg: 40 },
        red: { rgb: [170, 0, 0], fg: 31, bg: 41 },
        green: { rgb: [0, 170, 0], fg: 32, bg: 42 },
        yellow: { rgb: [170, 85, 0], fg: 33, bg: 43 },
        blue: { rgb: [0,   0, 170], fg: 34, bg: 44 },
        magenta: { rgb: [170, 0, 170], fg: 35, bg: 45 },
        cyan: { rgb: [0, 170, 170], fg: 36, bg: 46 },
        white: { rgb: [170, 170, 170], fg: 37, bg: 47 },
        bright_black: { rgb: [85, 85, 85], fg: 90, bg: 100 },
        bright_red: { rgb: [255, 85, 85], fg: 91, bg: 101 },
        bright_green: { rgb: [85, 255, 85], fg: 92, bg: 102 },
        bright_yellow: { rgb: [255, 255, 85], fg: 93, bg: 103 },
        bright_blue: { rgb: [85, 85, 255], fg: 94, bg: 104 },
        bright_magenta: { rgb: [255, 85, 255], fg: 95, bg: 105 },
        bright_cyan: { rgb: [85, 255, 255], fg: 96, bg: 106 },
        bright_white: { rgb: [255, 255, 255], fg: 97, bg: 107 }
      }.freeze

      # Channel levels of the xterm 256-color cube (unevenly spaced) and gray ramp.
      CUBE_LEVELS = [0, 95, 135, 175, 215, 255].freeze
      GRAY_LEVELS = (8..238).step(10).to_a.freeze
      private_constant :CUBE_LEVELS, :GRAY_LEVELS

      # A "#rrggbb" String.
      def self.hex?(value) = value.is_a?(String) && HEX_COLOR_PATTERN.match?(value)

      # WCAG contrast ratio between two "#rrggbb" colors, from 1.0 to 21.0.
      def self.contrast_ratio(hex_a:, hex_b:)
        l1 = relative_luminance(hex_a)
        l2 = relative_luminance(hex_b)
        hi = [l1, l2].max
        lo = [l1, l2].min
        (hi + 0.05) / (lo + 0.05)
      end

      def self.relative_luminance(hex)
        r = hex[1, 2].to_i(16) / 255.0
        g = hex[3, 2].to_i(16) / 255.0
        b = hex[5, 2].to_i(16) / 255.0

        # WCAG sRGB transform
        rs = r <= 0.03928 ? (r / 12.92) : (((r + 0.055) / 1.055)**2.4)
        gs = g <= 0.03928 ? (g / 12.92) : (((g + 0.055) / 1.055)**2.4)
        bs = b <= 0.03928 ? (b / 12.92) : (((b + 0.055) / 1.055)**2.4)
        (0.2126 * rs) + (0.7152 * gs) + (0.0722 * bs)
      end

      def self.detect(env)
        return :none if no_color?(env)

        colorterm = env["COLORTERM"]
        term      = env["TERM"]
        return :truecolor if %w[truecolor 24bit].include?(colorterm)
        return :none      if term.nil? || term.empty? || term == "dumb"
        return :"256"     if term.include?("256color")

        :ansi
      end

      def self.no_color?(env)
        value = env["NO_COLOR"]
        !value.nil? && !value.empty?
      end

      # against: the background a foreground is drawn on. At 16 colors, a hex
      # foreground that would get the same named color as a hex background
      # takes the next nearest one instead, so the text stays readable.
      def self.to_escape(color, capability:, base:, against: nil)
        return "" if capability == :none
        return "" if color.nil?

        if color.is_a?(Array)
          hex, fallback = color
          return to_escape(fallback, capability:, base:) if capability == :ansi

          return to_escape(hex, capability:, base:, against:)
        end

        case color
        when Symbol then named_escape(name: color, base: base)
        when String then hex_escape(hex: color, capability: capability, base: base, against: against)
        else ""
        end
      end

      def self.named_escape(name:, base:)
        info = ANSI_16[name]
        return "\e[#{base == 38 ? 39 : 49}m" if name == :default
        return "" unless info

        code = base == 38 ? info[:fg] : info[:bg]
        "\e[#{code}m"
      end

      def self.hex_escape(hex:, capability:, base:, against: nil)
        return "" unless hex.match?(HEX_COLOR_PATTERN)

        r, g, b = hex_rgb(hex)
        case capability
        when :truecolor then "\e[#{base};2;#{r};#{g};#{b}m"
        when :"256"     then "\e[#{base};5;#{hex_to_256(r: r, g: g, b: b)}m"
        when :ansi      then named_escape(name: hex_to_ansi(r: r, g: g, b: b, avoid: ansi_name(against)), base: base)
        else ""
        end
      end

      def self.hex_rgb(hex) = [hex[1..2], hex[3..4], hex[5..6]].map { |pair| pair.to_i(16) }

      # Named color a background gets at 16 colors; nil for anything else.
      def self.ansi_name(color)
        return color if ANSI_16.key?(color)
        return ansi_name(color[1]) if color.is_a?(Array)
        return unless hex?(color)

        r, g, b = hex_rgb(color)
        hex_to_ansi(r: r, g: g, b: b)
      end

      # Nearest entry in the fixed part of the xterm palette: the 6x6x6 cube
      # (16-231) or the gray ramp (232-255).
      def self.hex_to_256(r:, g:, b:) # rubocop:disable Naming/VariableNumber
        rgb = [r, g, b]
        [nearest_cube_entry(rgb), nearest_gray_entry(rgb)].min_by do |_index, entry|
          rgb.zip(entry).sum { |want, have| (want - have)**2 }
        end.first
      end

      # Both return [palette index, [r, g, b]].
      def self.nearest_cube_entry(rgb)
        steps = rgb.map { |channel| nearest_step(CUBE_LEVELS, channel) }
        [16 + (36 * steps[0]) + (6 * steps[1]) + steps[2], CUBE_LEVELS.values_at(*steps)]
      end

      # The gray nearest the channel mean is the nearest gray.
      def self.nearest_gray_entry(rgb)
        step = nearest_step(GRAY_LEVELS, rgb.sum / 3.0)
        [232 + step, [GRAY_LEVELS[step]] * 3]
      end

      def self.nearest_step(levels, value)
        levels.each_index.min_by { |idx| (levels[idx] - value).abs }
      end

      def self.hex_to_ansi(r:, g:, b:, avoid: nil)
        ANSI_16.except(avoid).min_by do |_name, info|
          ar, ag, ab = info[:rgb]
          ((r - ar)**2) + ((g - ag)**2) + ((b - ab)**2)
        end.first
      end

      private_class_method :no_color?, :named_escape, :hex_escape, :hex_to_256, :hex_to_ansi, # rubocop:disable Naming/VariableNumber
                           :hex_rgb, :ansi_name, :nearest_cube_entry, :nearest_gray_entry, :nearest_step,
                           :relative_luminance
    end
  end
end
