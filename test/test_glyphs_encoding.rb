# frozen_string_literal: true

require "test_helper"

# Content often arrives in an encoding other than UTF-8: IO#read(n) and
# readpartial return BINARY, and a file may be read as UTF-16. Glyphs.sanitize
# normalizes to valid UTF-8 (invalid or unmappable bytes become U+FFFD) so the
# rendering layer never raises on it.
class TestGlyphsEncoding < Minitest::Test
  Glyphs = Thaum::Rendering::Glyphs

  def setup
    @buf = Thaum::Rendering::Buffer.new(width: 10, height: 2)
    @canvas = Thaum::Rendering::Canvas.new(buffer: @buf, rect: Thaum::Rect.new(x: 0, y: 0, width: 10, height: 2))
  end

  def chars(y: 0) = (0...@buf.width).map { |x| @buf.cell(x: x, y: y).char }

  def test_binary_that_is_valid_utf8_decodes
    out = Glyphs.sanitize("caf\xC3\xA9".b)
    assert_equal "café", out
    assert_equal Encoding::UTF_8, out.encoding
  end

  def test_binary_with_invalid_high_bytes_is_scrubbed
    assert_equal "a�b", Glyphs.sanitize("a\xFFb".b)
  end

  def test_binary_controls_are_still_replaced
    assert_equal "␛é", Glyphs.sanitize("\e\xC3\xA9".b)
  end

  def test_binary_input_is_not_mutated
    str = "caf\xC3\xA9".b
    Glyphs.sanitize(str)
    assert_equal Encoding::BINARY, str.encoding
  end

  def test_utf16_is_transcoded
    assert_equal "café", Glyphs.sanitize("café".encode(Encoding::UTF_16LE))
  end

  def test_invalid_utf8_is_scrubbed
    assert_equal "a�b", Glyphs.sanitize(+"a\xFFb")
  end

  def test_valid_utf8_is_returned_as_is
    str = "café"
    assert_same str, Glyphs.sanitize(str)
  end

  def test_ascii_only_us_ascii_is_returned_as_is
    str = 42.to_s
    assert_same str, Glyphs.sanitize(str)
  end

  def test_encoding_with_no_converter_does_not_raise
    assert_equal "abc", Glyphs.sanitize("abc".dup.force_encoding(Encoding::UTF_7))
    assert_equal "a\uFFFDb", Glyphs.sanitize("a\xFFb".dup.force_encoding(Encoding::UTF_7))
  end

  def test_ascii_only_latin1_controls_are_replaced
    assert_equal "a␛", Glyphs.sanitize("a\e".encode(Encoding::ISO_8859_1))
    assert_equal "a␛", Glyphs.sanitize("a\e".b)
  end

  def test_canvas_draws_binary_utf8
    @canvas.text(content: "caf\xC3\xA9".b)
    assert_equal %w[c a f é], chars.first(4)
  end

  def test_canvas_draws_binary_with_invalid_bytes
    @canvas.text(content: "a\xFFb".b)
    assert_equal ["a", "�", "b"], chars.first(3)
  end

  def test_canvas_draws_utf16
    @canvas.text(content: "café".encode(Encoding::UTF_16LE))
    assert_equal %w[c a f é], chars.first(4)
  end

  def test_canvas_draws_invalid_utf8
    @canvas.text(content: +"a\xFFb")
    assert_equal ["a", "�", "b"], chars.first(3)
  end

  def test_canvas_word_wraps_binary
    @canvas.text(content: "caf\xC3\xA9 ol\xC3\xA9".b, wrap: :word, x: 0)
    assert_equal %w[c a f é], chars.first(4)
  end

  def test_canvas_word_wraps_invalid_utf8
    @canvas.text(content: +"a\xFFb\nc", wrap: :word)
    assert_equal ["a", "�", "b"], chars.first(3)
    assert_equal ["c"], chars(y: 1).first(1)
  end

  def test_styled_runs_accept_binary
    @canvas.text(content: [["caf\xC3\xA9".b, nil]])
    assert_equal %w[c a f é], chars.first(4)
  end

  def test_measure_binary
    assert_equal 4, @canvas.measure(content: "caf\xC3\xA9".b)[:width]
  end
end
