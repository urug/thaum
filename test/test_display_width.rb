# frozen_string_literal: true

require "test_helper"

# unicode-display_width 3 picks an emoji width mode from the environment
# (CI=1 -> :rgi, TERM_PROGRAM=iTerm.app -> :all, otherwise :none). Canvas
# paints one codepoint per cell but aligns by whole-string width, so the two
# must agree no matter where the tests (or the app) run. Thaum pins the mode
# instead of inheriting it; these tests force the most aggressive detected
# mode and check that the pin holds.
class TestDisplayWidth < Minitest::Test
  EMOJI_SEQUENCES = {
    "VS16 heart" => "❤️",
    "keycap" => "1️⃣",
    "ZWJ family" => "\u{1F468}‍\u{1F469}‍\u{1F467}",
    "skin tone" => "\u{1F44D}\u{1F3FD}"
  }.freeze

  def setup
    support  = Unicode::DisplayWidth::EmojiSupport
    original = support.method(:recommended)
    support.define_singleton_method(:recommended) { :all }
    @restore = -> { support.define_singleton_method(:recommended, original) }
  end

  def teardown
    @restore.call
  end

  def test_string_width_equals_sum_of_codepoint_widths
    EMOJI_SEQUENCES.each do |label, str|
      per_char = str.each_char.sum { |c| Thaum.display_width(c) }
      assert_equal per_char, Thaum.display_width(str), "#{label} (#{str.inspect})"
    end
  end

  def test_centered_emoji_sequence_lands_where_its_cells_are_painted
    buf    = Thaum::Rendering::Buffer.new(width: 11, height: 1)
    canvas = Thaum::Rendering::Canvas.new(buffer: buf, rect: Thaum::Rect.new(x: 0, y: 0, width: 11, height: 1))
    canvas.text(content: "ab❤️", y: 0, align: :center)
    # Painted per codepoint: a, b, heart (1 col), VS16 (0 cols) = 3 columns,
    # so centering in 11 starts at (11 - 3) / 2 = 4 (3 if measured as 4 wide).
    assert_equal "a", buf.cell(x: 4, y: 0).char
  end
end
