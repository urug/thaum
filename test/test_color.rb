# frozen_string_literal: true

require "test_helper"
require "support/terminal_palette"

class TestColor < Minitest::Test
  include TerminalPalette

  # --- Capability detection ---

  def test_detect_truecolor_via_colorterm
    assert_equal :truecolor, Thaum::Rendering::Color.detect("COLORTERM" => "truecolor", "TERM" => "xterm")
  end

  def test_detect_truecolor_via_24bit
    assert_equal :truecolor, Thaum::Rendering::Color.detect("COLORTERM" => "24bit", "TERM" => "xterm")
  end

  def test_detect_256_color_via_term
    assert_equal :"256", Thaum::Rendering::Color.detect("TERM" => "xterm-256color")
  end

  def test_detect_ansi_for_plain_xterm
    assert_equal :ansi, Thaum::Rendering::Color.detect("TERM" => "xterm")
  end

  def test_detect_none_for_dumb_terminal
    assert_equal :none, Thaum::Rendering::Color.detect("TERM" => "dumb")
  end

  def test_detect_none_for_empty_env
    assert_equal :none, Thaum::Rendering::Color.detect({})
  end

  def test_detect_none_when_no_color_set_overrides_truecolor
    assert_equal :none,
                 Thaum::Rendering::Color.detect("NO_COLOR" => "1", "COLORTERM" => "truecolor", "TERM" => "xterm")
  end

  def test_detect_ignores_empty_no_color
    assert_equal :truecolor,
                 Thaum::Rendering::Color.detect("NO_COLOR" => "", "COLORTERM" => "truecolor", "TERM" => "xterm")
  end

  def test_detect_unaffected_when_no_color_absent
    assert_equal :truecolor, Thaum::Rendering::Color.detect("COLORTERM" => "truecolor", "TERM" => "xterm")
  end

  # --- to_escape: truecolor capability ---

  def test_hex_on_truecolor_emits_truecolor_escape
    assert_equal "\e[38;2;255;107;107m",
                 Thaum::Rendering::Color.to_escape("#ff6b6b", capability: :truecolor, base: 38)
  end

  def test_named_color_on_truecolor_uses_ansi_code
    assert_equal "\e[31m", Thaum::Rendering::Color.to_escape(:red, capability: :truecolor, base: 38)
  end

  # --- to_escape: 256 capability ---

  def test_hex_on_256_emits_indexed_escape
    out = Thaum::Rendering::Color.to_escape("#ff6b6b", capability: :"256", base: 38)
    assert_match(/\A\e\[38;5;\d+m\z/, out)
  end

  def test_hex_on_256_maps_every_cube_level_to_its_own_index
    [0x00, 0x5f, 0x87, 0xaf, 0xd7, 0xff].each_with_index do |level, idx|
      hex = hex_string([level, 0, 0])

      assert_equal "\e[48;5;#{16 + (36 * idx)}m",
                   Thaum::Rendering::Color.to_escape(hex, capability: :"256", base: 48), hex
    end
  end

  def test_hex_on_256_uses_the_gray_ramp
    assert_equal "\e[48;5;232m", Thaum::Rendering::Color.to_escape("#080808", capability: :"256", base: 48)
    assert_equal "\e[48;5;235m", Thaum::Rendering::Color.to_escape("#1e1e2e", capability: :"256", base: 48)
    assert_equal "\e[48;5;237m", Thaum::Rendering::Color.to_escape("#313244", capability: :"256", base: 48)
    assert_equal "\e[48;5;255m", Thaum::Rendering::Color.to_escape("#eeeeee", capability: :"256", base: 48)
  end

  def test_hex_on_256_keeps_black_and_white_at_the_cube_corners
    assert_equal "\e[48;5;16m",  Thaum::Rendering::Color.to_escape("#000000", capability: :"256", base: 48)
    assert_equal "\e[48;5;231m", Thaum::Rendering::Color.to_escape("#ffffff", capability: :"256", base: 48)
  end

  # Compares distances, not indices: some colors are equally far from two entries.
  def test_hex_on_256_is_never_farther_than_the_nearest_palette_entry
    levels = (0..255).step(15).to_a
    levels.product(levels, levels) do |rgb|
      hex    = hex_string(rgb)
      chosen = Thaum::Rendering::Color.to_escape(hex, capability: :"256", base: 48)[/5;(\d+)m/, 1].to_i
      best   = XTERM_256.each_value.map { |entry| distance(entry, rgb) }.min

      assert_equal best, distance(XTERM_256.fetch(chosen), rgb), "#{hex} mapped to #{chosen}"
    end
  end

  # --- to_escape: ansi capability ---

  def test_hex_on_ansi_maps_to_nearest_named
    # Pure red maps to :red (sgr 31)
    assert_equal "\e[31m", Thaum::Rendering::Color.to_escape("#ff0000", capability: :ansi, base: 38)
  end

  def test_hex_on_ansi_pure_white_maps_to_bright_white
    assert_equal "\e[97m", Thaum::Rendering::Color.to_escape("#ffffff", capability: :ansi, base: 38)
  end

  def test_hex_on_ansi_black_maps_to_black
    assert_equal "\e[30m", Thaum::Rendering::Color.to_escape("#000000", capability: :ansi, base: 38)
  end

  def test_hex_on_ansi_avoids_the_named_color_of_against
    assert_equal "\e[90m", Thaum::Rendering::Color.to_escape("#616e88", capability: :ansi, base: 38)
    refute_equal "\e[90m", Thaum::Rendering::Color.to_escape("#616e88", capability: :ansi, base: 38, against: "#2e3440")
  end

  def test_against_accepts_a_named_background_or_a_fallback_pair
    refute_equal "\e[90m",
                 Thaum::Rendering::Color.to_escape("#616e88", capability: :ansi, base: 38, against: :bright_black)
    refute_equal "\e[90m",
                 Thaum::Rendering::Color.to_escape("#616e88", capability: :ansi, base: 38,
                                                              against: ["#000000", :bright_black])
  end

  def test_against_changes_nothing_when_the_colors_already_differ
    assert_equal Thaum::Rendering::Color.to_escape("#cdd6f4", capability: :ansi, base: 38),
                 Thaum::Rendering::Color.to_escape("#cdd6f4", capability: :ansi, base: 38, against: "#1e1e2e")
  end

  def test_against_changes_nothing_above_16_colors
    assert_equal Thaum::Rendering::Color.to_escape("#616e88", capability: :"256", base: 38),
                 Thaum::Rendering::Color.to_escape("#616e88", capability: :"256", base: 38, against: "#2e3440")
  end

  # --- to_escape: none capability ---

  def test_any_color_on_none_emits_nothing
    assert_equal "", Thaum::Rendering::Color.to_escape("#ff6b6b", capability: :none, base: 38)
    assert_equal "", Thaum::Rendering::Color.to_escape(:red,      capability: :none, base: 38)
    assert_equal "", Thaum::Rendering::Color.to_escape(:default,  capability: :none, base: 38)
  end

  # --- Fallback tuples ---

  def test_fallback_tuple_on_truecolor_uses_hex
    assert_equal "\e[38;2;255;107;107m",
                 Thaum::Rendering::Color.to_escape(["#ff6b6b", :red], capability: :truecolor, base: 38)
  end

  def test_fallback_tuple_on_ansi_uses_named
    assert_equal "\e[31m",
                 Thaum::Rendering::Color.to_escape(["#ff6b6b", :red], capability: :ansi, base: 38)
  end

  def test_fallback_tuple_on_256_uses_hex_mapping
    out = Thaum::Rendering::Color.to_escape(["#ff6b6b", :red], capability: :"256", base: 38)
    assert_match(/\A\e\[38;5;\d+m\z/, out)
  end

  # --- Background base ---

  def test_bg_base_is_used
    assert_equal "\e[48;2;30;30;46m",
                 Thaum::Rendering::Color.to_escape("#1e1e2e", capability: :truecolor, base: 48)
  end

  # --- Default ---

  def test_default_emits_sgr_default
    assert_equal "\e[39m", Thaum::Rendering::Color.to_escape(:default, capability: :truecolor, base: 38)
    assert_equal "\e[49m", Thaum::Rendering::Color.to_escape(:default, capability: :truecolor, base: 48)
  end

  # --- Bad input ---

  def test_unknown_color_emits_nothing
    assert_equal "", Thaum::Rendering::Color.to_escape("not a color", capability: :truecolor, base: 38)
    assert_equal "", Thaum::Rendering::Color.to_escape(nil, capability: :truecolor, base: 38)
  end

  private

  def distance(one, other) = one.zip(other).sum { |a, b| (a - b)**2 }
end
