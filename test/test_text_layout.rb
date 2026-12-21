# frozen_string_literal: true

require "test_helper"

# TextLayout breaks a string into the lines Canvas#text draws, without a
# Canvas or a Buffer, so text can be measured before anything is painted.
class TestTextLayout < Minitest::Test
  LAYOUT = Thaum::Rendering::TextLayout

  def test_unwrapped_content_is_one_sanitized_line
    assert_equal ["a\u241Bb"], LAYOUT.lines(content: "a\eb", wrap: :none, width: 10)
    assert_equal ["a\u240Ab"], LAYOUT.lines(content: "a\nb", wrap: :none, width: 10)
  end

  def test_wrapped_content_breaks_on_whitespace_and_newlines
    assert_equal %w[hello world again], LAYOUT.lines(content: "hello world\nagain", wrap: :word, width: 8)
  end

  def test_a_word_longer_than_the_width_stays_whole
    assert_equal %w[abcdefgh ij], LAYOUT.lines(content: "abcdefgh ij", wrap: :word, width: 4)
  end

  def test_zero_width_does_not_wrap
    assert_equal ["a b"], LAYOUT.lines(content: "a b", wrap: :word, width: 0)
  end

  def test_empty_content_is_one_empty_line
    assert_equal [""], LAYOUT.lines(content: "", wrap: :word, width: 5)
    assert_equal({ width: 0, height: 1 }, LAYOUT.measure(content: "", wrap: :word, width: 5))
  end

  def test_measure_is_the_widest_line_and_the_line_count
    assert_equal({ width: 6, height: 2 }, LAYOUT.measure(content: "hello, world", wrap: :word, width: 8))
    assert_equal({ width: 6, height: 1 }, LAYOUT.measure(content: "日本語", wrap: :none, width: 2))
  end

  def test_canvas_measure_gives_the_same_answer
    canvas = Thaum::Rendering::Canvas.new(buffer: Thaum::Rendering::Buffer.new(width: 8, height: 2),
                                          rect: Thaum::Rect.new(x: 0, y: 0, width: 8, height: 2))
    ["hello, world", "日本語 かな", "a\eb c"].each do |content|
      %i[none word].each do |wrap|
        assert_equal LAYOUT.measure(content: content, wrap: wrap, width: 8),
                     canvas.measure(content: content, wrap: wrap), "#{content.inspect} wrap: #{wrap}"
      end
    end
  end

  def test_width_is_the_drawn_width_of_a_string_a_scalar_or_styled_runs
    assert_equal 3, LAYOUT.width("日a")
    assert_equal 2, LAYOUT.width(42)
    assert_equal 3, LAYOUT.width("a\eb")
    assert_equal 5, LAYOUT.width([["ab", nil], ["日c", nil]])
  end
end
