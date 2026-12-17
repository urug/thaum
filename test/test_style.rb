# frozen_string_literal: true

require "test_helper"

class TestStyle < Minitest::Test
  def test_default_attributes
    style = Thaum::Rendering::Style.new
    assert_nil style.fg
    assert_nil style.bg
    assert_equal false, style.bold
    assert_equal false, style.italic
    assert_equal false, style.underline
    assert_equal false, style.dim
  end

  def test_highlight_defaults_off_and_counts_as_styling
    assert_equal false, Thaum::Rendering::Style.new.highlight
    refute_predicate Thaum::Rendering::Style.new(highlight: true), :empty?
  end
end
