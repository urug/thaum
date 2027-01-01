# frozen_string_literal: true

require "test_helper"

# lib/thaum/rendering/width_table.rb is generated from unicode-display_width
# (`rake unicode:widths`), which Thaum no longer loads at run time. These
# tests hold the table, and Glyphs.width built on it, to the gem's answers
# under the options Thaum always measured with, so a hand edit, a bad
# regeneration or a broken lookup shows up here. The gem is a development
# dependency, so it is required here and nowhere in lib.
class TestWidthTable < Minitest::Test
  OPTIONS = { ambiguous: 1, emoji: false }.freeze
  SURROGATES = (0xD800..0xDFFF)
  TABLE = File.expand_path("../lib/thaum/rendering/width_table.rb", __dir__)

  def setup
    require "unicode/display_width"
    require "unicode/emoji"
  end

  def test_table_gives_the_gems_width_for_every_codepoint
    bad = []
    (0..0x10FFFF).each do |cp|
      next if SURROGATES.cover?(cp)

      gem = Unicode::DisplayWidth.of(cp.chr(Encoding::UTF_8), **OPTIONS)
      table = Thaum::Rendering::Glyphs.send(:codepoint_width, cp)
      bad << format("U+%<cp>04X table=%<table>d gem=%<gem>d", cp:, table:, gem:) if table != gem && bad.size < 10
    end

    assert_empty bad, "width table disagrees with unicode-display_width #{Unicode::DisplayWidth::VERSION}"
  end

  def test_every_emoji_sequence_measures_as_before
    sequences = Unicode::Emoji.list.values.flat_map(&:values).flatten

    assert_operator sequences.size, :>, 3000
    assert_clusters_match(sequences)
  end

  # CRLF is the one multi-codepoint cluster that is all ASCII, and the gem
  # measures ASCII on a separate path from its codepoint table.
  def test_crlf_measures_as_before
    assert_equal 0, Thaum::Rendering::Glyphs.width("\r\n")
    assert_clusters_match(["\r\n"])
  end

  def test_mixed_clusters_measure_as_before
    rng = Random.new(42)
    pool = [*0x20..0x7E, *0x300..0x36F, *0x1100..0x11FF, 0x200D, 0xFE0F, 0xFE0E, *0x1F3FB..0x1F3FF,
            *0x1F1E6..0x1F1FF, *0x4E00..0x4E40, *0x1F600..0x1F64F, *0xAC00..0xAC40, 0x20E3, *0x0E00..0x0E7F,
            0x2E3B, 0xE0001, *0xE0020..0xE007F]
    strings = Array.new(20_000) { Array.new(rng.rand(1..6)) { pool.sample(random: rng) }.pack("U*") }

    assert_clusters_match(strings)
  end

  # Buffer#set and Canvas hand Glyphs.width a cluster in whatever encoding
  # the caller had. The gem took BINARY bytes as UTF-8 and transcoded other
  # encodings before measuring, so "é" read from IO#read is 1 column, not
  # the 2 its two bytes would sum to.
  def test_non_utf8_clusters_measure_as_before
    clusters = ["é".b, "漢".b, "👍🏽".b, "é".encode("ISO-8859-1"), "漢".encode("Shift_JIS"), "漢".encode("EUC-JP")]

    assert_equal 1, Thaum::Rendering::Glyphs.width("é".b)
    clusters.each do |c|
      assert_equal gem_width(c), Thaum::Rendering::Glyphs.width(c), "#{c.encoding} #{c.bytes.inspect}"
    end
  end

  def test_header_names_the_gem_version_the_test_checks_against
    version = "unicode-display_width #{Unicode::DisplayWidth::VERSION} (Unicode #{Unicode::DisplayWidth::UNICODE_VERSION})"

    assert_includes File.read(TABLE), version, "regenerate with `bundle exec rake unicode:widths`"
  end

  private

  # What Glyphs.width returned when it asked the gem: the same 1-char ASCII
  # shortcut, then the gem's width clamped to the 0..2 columns a cell holds.
  def gem_width(cluster)
    return 1 if cluster.ascii_only? && cluster.length == 1

    Unicode::DisplayWidth.of(cluster, **OPTIONS).clamp(0, 2)
  end

  def assert_clusters_match(strings)
    bad = []
    strings.each do |str|
      str.each_grapheme_cluster do |c|
        next if Thaum::Rendering::Glyphs.width(c) == gem_width(c) || bad.size >= 10

        bad << "#{c.codepoints.map { |cp| format('U+%04X', cp) }.join(' ')} " \
               "glyphs=#{Thaum::Rendering::Glyphs.width(c)} gem=#{gem_width(c)}"
      end
    end

    assert_empty bad
  end
end
