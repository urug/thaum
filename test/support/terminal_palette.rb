# frozen_string_literal: true

# What a terminal actually displays for the escapes Thaum::Rendering::Color emits.
# XTERM_256 is written out independently of lib/thaum/rendering/color.rb on purpose:
# deriving it from the code under test would hide a wrong cube level.
module TerminalPalette
  CUBE_LEVELS = [0, 95, 135, 175, 215, 255].freeze

  # Index => [r, g, b] for the fixed part of the palette (16-255). Indices
  # 0-15 are the user's own ANSI colors.
  XTERM_256 = (
    CUBE_LEVELS.product(CUBE_LEVELS, CUBE_LEVELS) +
    (8..238).step(10).map { |gray| [gray, gray, gray] }
  ).each_with_index.to_h { |rgb, idx| [idx + 16, rgb] }.freeze

  # against: the background a foreground is drawn on, as the renderer passes it.
  def displayed_hex(color, capability:, against: nil)
    escape = Thaum::Rendering::Color.to_escape(color, capability: capability, base: 48, against: against)
    rgb = if capability == :"256"
            XTERM_256.fetch(escape[/5;(\d+)m/, 1].to_i)
          else
            Thaum::Rendering::Color::ANSI_16.each_value.find { |info| escape == "\e[#{info[:bg]}m" }.fetch(:rgb)
          end
    hex_string(rgb)
  end

  def hex_string(rgb) = "##{rgb.pack('C3').unpack1('H*')}"
end
