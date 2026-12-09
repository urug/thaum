# frozen_string_literal: true

require "test_helper"

# unicode-display_width 3 picks an emoji width mode from the environment
# (CI=1 -> :rgi, TERM_PROGRAM=iTerm.app -> :all, otherwise :none). Left to
# that, the same grapheme cluster ("❤️" = U+2764 U+FE0F) measures 1 column on
# one machine and 2 on another, so Canvas layout would differ between a dev
# laptop, CI, and a user's terminal. Thaum pins the mode (emoji: false, the
# 2.x semantics) instead of inheriting it; these tests force the most
# aggressive detected mode and check that the pin holds.
class TestDisplayWidth < Minitest::Test
  VS16 = "️"
  ZWJ  = "‍"

  EMOJI_SEQUENCES = {
    "VS16 heart" => "❤#{VS16}",
    "keycap" => "1#{VS16}⃣",
    "ZWJ family" => "\u{1F468}#{ZWJ}\u{1F469}#{ZWJ}\u{1F467}",
    "skin tone" => "\u{1F44D}\u{1F3FD}"
  }.freeze

  def setup
    support  = Unicode::DisplayWidth::EmojiSupport
    original = support.method(:recommended)
    replace  = lambda do |impl|
      support.singleton_class.remove_method(:recommended)
      support.define_singleton_method(:recommended, impl)
    end
    replace.call(-> { :all })
    @restore = -> { replace.call(original) }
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

  def test_centered_vs16_emoji_uses_pinned_width
    buf    = Thaum::Rendering::Buffer.new(width: 11, height: 1)
    canvas = Thaum::Rendering::Canvas.new(buffer: buf, rect: Thaum::Rect.new(x: 0, y: 0, width: 11, height: 1))
    canvas.text(content: "ab❤#{VS16}", y: 0, align: :center)
    # Clusters: a (1), b (1), heart+VS16 (1 with emoji: false) = 3 columns,
    # so centering in 11 starts at (11 - 3) / 2 = 4. Unpinned under :all the
    # heart cluster is 2 wide, the line is 4, and "a" lands at 3.
    assert_equal "a", buf.cell(x: 4, y: 0).char
  end
end
