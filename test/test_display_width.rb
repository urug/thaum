# frozen_string_literal: true

require "test_helper"
require "open3"
require "rbconfig"

# Widths must not depend on the terminal. unicode-display_width 3, which
# Thaum's width table is generated from, picks an emoji width mode from the
# environment (CI=1 -> :rgi, TERM_PROGRAM=iTerm.app -> :all, otherwise
# :none); left to that, "❤️" (U+2764 U+FE0F) would measure 1 column on one
# machine and 2 on another, and Canvas layout would differ between a dev
# laptop, CI, and a user's terminal. The table is generated with the mode
# pinned off (emoji: false, the 2.x semantics) and Thaum reads no ENV; these
# tests check the widths that gives, and that they hold under the
# environments the gem would have reacted to.
class TestDisplayWidth < Minitest::Test
  VS16 = "️"
  ZWJ  = "‍"
  LIB  = File.expand_path("../lib", __dir__)

  # Each sequence is one grapheme cluster, drawn as one glyph, so its width
  # is that glyph's 1 or 2 columns, never the sum of its codepoints.
  EMOJI_SEQUENCES = {
    "VS16 heart" => ["❤#{VS16}", 1],
    "keycap" => ["1#{VS16}⃣", 1],
    "ZWJ family" => ["\u{1F468}#{ZWJ}\u{1F469}#{ZWJ}\u{1F467}", 2],
    "skin tone" => ["\u{1F44D}\u{1F3FD}", 2]
  }.freeze

  # The variables unicode-display_width 3 reads to guess an emoji mode, set
  # each way it reacts to. nil unsets a variable.
  ENVIRONMENTS = [
    { "CI" => nil, "TERM_PROGRAM" => nil, "TERM" => nil },
    { "CI" => "1", "TERM_PROGRAM" => nil, "TERM" => nil },
    { "CI" => nil, "TERM_PROGRAM" => "iTerm.app", "TERM" => nil },
    { "CI" => nil, "TERM_PROGRAM" => "WezTerm", "TERM" => "xterm-kitty" }
  ].freeze

  def test_emoji_sequence_width_is_pinned_per_cluster
    EMOJI_SEQUENCES.each do |label, (str, width)|
      assert_equal width, Thaum.display_width(str), "#{label} (#{str.inspect})"
    end
  end

  # Each environment gets a fresh process, so anything read from ENV when
  # thaum loads, not only when it measures, would show up too.
  def test_widths_do_not_depend_on_the_environment
    expected = EMOJI_SEQUENCES.values.map(&:last)
    args = EMOJI_SEQUENCES.values.map { |str, _| str.codepoints.map { |cp| cp.to_s(16) }.join(",") }
    script = 'require "thaum"; p(ARGV.map { |h| Thaum.display_width(h.split(",").map(&:hex).pack("U*")) })'

    ENVIRONMENTS.each do |env|
      out, err, status = Open3.capture3(env, RbConfig.ruby, "-I", LIB, "-e", script, *args)

      assert status.success?, "subprocess failed under #{env}: #{err}"
      assert_equal expected.inspect, out.chomp, "widths under #{env.compact}"
    end
  end

  def test_centered_vs16_emoji_uses_pinned_width
    buf    = Thaum::Rendering::Buffer.new(width: 11, height: 1)
    canvas = Thaum::Rendering::Canvas.new(buffer: buf, rect: Thaum::Rect.new(x: 0, y: 0, width: 11, height: 1))
    canvas.text(content: "ab❤#{VS16}", y: 0, align: :center)
    # Clusters: a (1), b (1), heart+VS16 (1 with emoji: false) = 3 columns,
    # so centering in 11 starts at (11 - 3) / 2 = 4. Had the heart cluster
    # measured 2, as the gem's :all mode does, the line would be 4 and "a"
    # would land at 3.
    assert_equal "a", buf.cell(x: 4, y: 0).char
  end
end
