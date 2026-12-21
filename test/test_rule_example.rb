# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/rule"

# Drives the shipped example through the harness so it can't rot.
class TestRuleExample < Minitest::Test
  def screen
    @screen ||= begin
      text = nil
      Thaum::Test::Harness.run(RuleApp.new, cols: 60, rows: 16) { |h| text = h.text }
      text.lines.map(&:rstrip)
    end
  end

  def test_titles_sit_left_center_and_right
    assert screen[0].start_with?("─ left ─")
    assert_includes screen[2], "── center ──"
    assert_match(/─ right ─ │/, screen[4])
  end

  def test_each_line_style_is_shown
    %w[═ double ═ ━ heavy ━ ╌ dashed ╌ ┈ dotted ┈ - ascii -].each_slice(3) do |line, name, _|
      assert(screen.any? { |row| row.include?("#{line} #{name} #{line}") }, name)
    end
  end

  def test_a_vertical_rule_divides_the_columns
    assert(screen[0..14].all? { |row| row[29] == "│" })
  end
end
