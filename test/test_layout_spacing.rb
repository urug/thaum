# frozen_string_literal: true

require "test_helper"
require "thaum/minitest"
require "thaum/test"

# gap:, padding: and alignment drawn through a running App: the cells they
# leave belong to no Sigil, so nothing paints them.
class TestLayoutSpacing < Minitest::Test
  # A hex theme, whose selection stands apart from bg, so a painted cell
  # and an unpainted one look different.
  module HexTheme
    def on_mount = decree(thaum: { theme: :catppuccin_mocha })
  end

  def label(text) = Thaum::Text.new(content: text, bg: :selection)

  def test_gap_cells_are_left_unpainted
    a = label("aaa")
    b = label("bbb")
    c = label("ccc")
    app = Class.new do
      include Thaum::App
      include HexTheme

      define_method(:partition) do
        horizontal(gap: 1) do
          region(width: 3) { a }
          region(width: 3) { b }
          region(width: :fill) { c }
        end
      end
    end.new

    Thaum::Test::Harness.run(app, cols: 11, rows: 1) do |h|
      assert_equal "aaa bbb ccc", h.text
      assert_snapshot(actual: h.buffer.to_ansi_snapshot, name: "layout/gap")
    end
  end

  # An Octagram that paints its whole rect in one color, around one child.
  class Backed
    include Thaum::Octagram

    def initialize(child, padding:)
      @child = child
      @padding = padding
    end

    def partition = vertical { region(height: :fill, padding: @padding) { @child } }

    def render(canvas:, theme:) = canvas.fill(bg: theme.bar_bg)
  end

  def test_padding_shows_what_the_parent_painted
    app = Class.new do
      include Thaum::App
      include HexTheme

      define_method(:partition) do
        vertical { region(height: :fill) { Backed.new(Thaum::Text.new(content: "hi", bg: :selection), padding: 1) } }
      end
    end.new

    Thaum::Test::Harness.run(app, cols: 6, rows: 3) do |h|
      assert_equal "      \n hi   \n      ", h.text
      theme = app.theme
      assert_equal theme.bar_bg, h.buffer.cell(x: 0, y: 1).style.bg
      assert_equal theme.selection, h.buffer.cell(x: 1, y: 1).style.bg
      assert_snapshot(actual: h.buffer.to_ansi_snapshot, name: "layout/padding")
    end
  end

  def test_padding_under_the_app_is_left_blank
    text = Thaum::Text.new(content: "hi", bg: :selection)
    app = Class.new do
      include Thaum::App
      include HexTheme

      define_method(:partition) do
        vertical { region(height: :fill, padding: { left: 2, top: 1 }) { text } }
      end
    end.new

    Thaum::Test::Harness.run(app, cols: 5, rows: 2) do |h|
      assert_equal "     \n  hi ", h.text
      assert_equal Thaum::Rendering::Buffer.new(width: 1, height: 1).cell(x: 0, y: 0), h.buffer.cell(x: 0, y: 0)
    end
  end

  def test_align_leaves_the_unused_space_unpainted
    ok = label("ok")
    app = Class.new do
      include Thaum::App
      include HexTheme

      define_method(:partition) do
        vertical(align: :bottom) do
          region(height: 1) { horizontal(align: :center) { region(width: 2) { ok } } }
        end
      end
    end.new

    Thaum::Test::Harness.run(app, cols: 6, rows: 2) do |h|
      assert_equal "      \n  ok  ", h.text
      assert_snapshot(actual: h.buffer.to_ansi_snapshot, name: "layout/align")
    end
  end

  def test_content_sized_regions
    title = Thaum::Text.new(content: "two\nlines", wrap: :word, bg: :selection)
    ok    = Thaum::Button.new(label: "OK")
    rest  = label("rest")
    app = Class.new do
      include Thaum::App
      include HexTheme

      define_method(:partition) do
        vertical(gap: 1) do
          region(height: :content) { title }
          region(height: :content, width: :content, align: :center) { ok }
          region(height: :fill) { rest }
        end
      end
    end.new

    Thaum::Test::Harness.run(app, cols: 8, rows: 6) do |h|
      assert_equal ["two     ", "lines   ", "        ", "   OK   ", "        ", "rest    "], h.text.lines(chomp: true)
      assert_snapshot(actual: h.buffer.to_ansi_snapshot, name: "layout/content")
    end
  end
end
