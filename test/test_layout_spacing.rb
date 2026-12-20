# frozen_string_literal: true

require "test_helper"
require "thaum/minitest"
require "thaum/test"

# gap:, padding: and alignment drawn through a running App: the cells they
# leave belong to no Sigil, so nothing paints them.
class TestLayoutSpacing < Minitest::Test
  def label(text) = Thaum::Text.new(content: text, bg: :selection)

  def test_gap_cells_are_left_unpainted
    a = label("aaa")
    b = label("bbb")
    c = label("ccc")
    app = Class.new do
      include Thaum::App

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
end
