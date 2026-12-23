# frozen_string_literal: true

require "test_helper"
require "thaum/minitest"
require "thaum/test"

class TestSpacerWidget < Minitest::Test
  def buffer = @buffer ||= Thaum::Rendering::Buffer.new(width: 4, height: 2)

  def canvas
    @canvas ||= Thaum::Rendering::Canvas.new(buffer: buffer,
                                             rect: Thaum::Rect.new(x: 0, y: 0, width: 4, height: 2))
  end

  def theme = Thaum::Themes[:catppuccin_mocha]

  def all_cells = (0...2).flat_map { |y| (0...4).map { |x| buffer.cell(x: x, y: y) } }

  def test_default_fills_with_theme_bg
    Thaum::Spacer.new.render(canvas: canvas, theme: theme)

    assert(all_cells.all? { |c| c.char == " " && c.style.bg == theme.bg })
    assert_snapshot(actual: buffer.to_ansi_snapshot, name: "spacer/default")
  end

  def test_bg_token_fills_with_that_theme_color
    Thaum::Spacer.new(bg: :bar_bg).render(canvas: canvas, theme: theme)

    assert(all_cells.all? { |c| c.char == " " && c.style.bg == theme.bar_bg })
    assert_snapshot(actual: buffer.to_ansi_snapshot, name: "spacer/bar_bg")
  end

  def test_overwrites_whatever_was_drawn_underneath
    canvas.text(content: "junk", fg: theme.fg, bg: theme.selection)
    Thaum::Spacer.new.render(canvas: canvas, theme: theme)

    assert_equal "    ", buffer.row_text(y: 0)
    assert_equal theme.bg, buffer.cell(x: 0, y: 0).style.bg
  end

  def test_unknown_token_raises_at_construction
    error = assert_raises(ArgumentError) { Thaum::Spacer.new(bg: :nope) }
    assert_match(/nope/, error.message)
  end

  def test_hex_color_fills_with_that_color
    Thaum::Spacer.new(bg: "#ff0000").render(canvas: canvas, theme: theme)

    assert(all_cells.all? { |c| c.style.bg == "#ff0000" })
  end

  # A Symbol in a sigil option is a theme token, never an ANSI name.
  def test_ansi_name_is_rejected
    error = assert_raises(ArgumentError) { Thaum::Spacer.new(bg: :red) }
    assert_match(/\ASpacer bg: must be a Theme token/, error.message)
  end

  def test_not_focusable
    refute Thaum::Spacer.new.focusable?
  end

  class SpacerApp
    include Thaum::App

    attr_reader :input

    def initialize
      @input  = Thaum::TextInput.new
      @spacer = Thaum::Spacer.new
    end

    def partition
      vertical do
        region(height: 1)     { @input }
        region(height: :fill) { @spacer }
      end
    end
  end

  def test_click_and_tab_never_focus_a_spacer
    app = SpacerApp.new
    Thaum::Test::Harness.run(app, cols: 10, rows: 4) do |h|
      h.mouse(x: 2, y: 2, button: :left, action: :press)
      refute_kind_of Thaum::Spacer, h.focused

      h.key(:tab)
      assert_same app.input, h.focused
    end
  end
end
