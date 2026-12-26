# frozen_string_literal: true

require "test_helper"
require "stringio"

# ansi_dark and ansi_light draw in the terminal's own palette, so an app
# matches however the user has themed the terminal.
class TestAnsiThemes < Minitest::Test
  PALETTE = Thaum::Rendering::Color::ANSI_16.keys + [:default]

  def test_every_color_is_a_palette_name
    %i[ansi_dark ansi_light].each do |name|
      theme = Thaum::Themes[name]
      odd = theme.to_h.reject { |_token, color| PALETTE.include?(color) }
      assert_empty odd, name.to_s
    end
  end

  # :default leaves the terminal's own foreground and background showing.
  def test_text_and_background_are_the_terminals_own
    %i[ansi_dark ansi_light].each do |name|
      theme = Thaum::Themes[name]
      assert_equal %i[default default], [theme.fg, theme.bg], name.to_s
    end
  end

  # A selected row is the terminal's own fg and bg, swapped by reverse
  # video, so it shows whatever the palette.
  def test_selection_is_the_terminals_own_colors_reversed
    %i[ansi_dark ansi_light].each do |name|
      theme = Thaum::Themes[name]
      assert_equal %i[default default], [theme.selection_fg, theme.selection], name.to_s
      assert_includes rendered(Thaum::Select.new(items: %w[x]), theme), "\e[7m", name.to_s
    end
  end

  def test_ansi_dark_is_the_default_theme
    assert_same Thaum::Themes[:ansi_dark], Thaum::Themes::DEFAULT
  end

  # A Symbol in a Sigil option is a token; the palette name it resolves to
  # is a color, not another token, and paints as that named color.
  def test_a_token_resolves_to_a_palette_name_that_paints_as_itself
    theme = Thaum::Themes[:ansi_dark]
    accent = theme.resolve(:accent)

    refute Thaum::Theme.token?(accent)
    assert_equal accent, theme.resolve(accent)
    assert_includes rendered(Thaum::Spacer.new(bg: :accent), theme),
                    Thaum::Rendering::Color.to_escape(accent, capability: :ansi, base: 48)
  end

  private

  def rendered(sigil, theme, capability: :truecolor)
    buf    = Thaum::Rendering::Buffer.new(width: 4, height: 1)
    canvas = Thaum::Rendering::Canvas.new(buffer: buf, rect: Thaum::Rect.new(x: 0, y: 0, width: 4, height: 1))
    sigil.render(canvas: canvas, theme: theme)
    out = StringIO.new
    Thaum::Rendering::Renderer.new(output: out, capability: capability).present(buf)
    out.string
  end
end
