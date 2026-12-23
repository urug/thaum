# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require "thaum/minitest"
require_relative "../examples/panel"

# Drives the shipped example through the harness so it can't rot.
class TestPanelExample < Minitest::Test
  def run_app(&) = Thaum::Test::Harness.run(PanelApp.new, cols: 40, rows: 12, &)

  def test_renders_the_joined_grid
    run_app do |h|
      assert_snapshot(actual: h.text, name: "panel/example")
      rows = h.text.split("\n")
      assert_match(/\A┌ Languages ─+┬ Options ─+┐\z/, rows[0])
      assert(rows.any? { |row| row =~ /\A├ Detail ─+┼ Keys ─+┤\z/ })
      assert_match(/\A└─+┴─+┘\z/, rows.last)
    end
  end

  def test_the_focused_panel_is_accented
    run_app do |h|
      theme = h.app.theme
      assert_same h.app.languages, h.focused
      assert_equal theme.accent, h.buffer.cell(x: 0, y: 0).style.fg

      h.key(:tab)

      assert_same h.app.wrap, h.focused
      assert_equal theme.border, h.buffer.cell(x: 0, y: 0).style.fg
      assert_equal theme.accent, h.buffer.cell(x: 39, y: 0).style.fg
    end
  end

  # Options is one Tab stop: ↓ reaches Numbers inside it, Tab leaves it in
  # one press, and Tab back lands on Numbers, the checkbox left there.
  def test_arrows_move_inside_a_panel_and_tab_moves_between_panels
    run_app do |h|
      h.key(:tab)

      assert_same h.app.wrap, h.focused
      h.key(:down)

      assert_same h.app.numbers, h.focused
      h.key(:down)

      assert_same h.app.numbers, h.focused, "↓ at the bottom of Options goes nowhere"
      h.key(:tab)

      assert_same h.app.languages, h.focused
      h.key(:tab)

      assert_same h.app.numbers, h.focused
    end
  end

  def test_choosing_a_language_updates_the_detail_panel_title
    run_app do |h|
      h.key(:down).key(:enter)

      assert_equal "Python", h.app.detail.title
      assert_includes h.text, " Python "
    end
  end

  def test_escape_quits
    run_app do |h|
      h.key(:escape)

      refute h.running?
    end
  end
end
