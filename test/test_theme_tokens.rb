# frozen_string_literal: true

require "test_helper"

class TestThemeTokens < Minitest::Test
  Theme = Thaum::Theme

  def theme = Thaum::Themes[:catppuccin_mocha]

  def test_token_is_a_symbol_naming_a_theme_color
    assert Theme.token?(:error_fg)
    assert Theme.token?(:bar_bg)
    assert Theme.token?(:bar_fg)
    assert Theme.token?(:match_fg)
    refute Theme.token?(:red), "an ANSI name is not a theme token"
    refute Theme.token?("error_fg")
    refute Theme.token?(nil)
  end

  def test_tokens_lists_every_token_in_declaration_order
    assert_equal Theme.members, Theme.tokens
    assert_equal :bg, Theme.tokens.first
    assert(Theme.tokens.all? { |name| Theme.token?(name) })
  end

  def test_resolve_looks_up_a_token_in_this_theme
    assert_equal theme.error_fg, theme.resolve(:error_fg)
    assert_equal Thaum::Themes[:nord].bar_bg, Thaum::Themes[:nord].resolve(:bar_bg)
    assert_equal "#abcdef", theme.with(bar_fg: "#abcdef").resolve(:bar_fg)
  end

  def test_resolve_passes_raw_colors_through
    assert_nil theme.resolve(nil)
    assert_equal "#ff0000", theme.resolve("#ff0000")
    assert_equal ["#ff0000", :red], theme.resolve(["#ff0000", :red])
  end

  def test_check_color_accepts_tokens_and_raw_colors
    assert_nil Theme.check_color!(nil, name: "Thing bg:")
    [:bar_bg, "#a1B2c3", ["#ff0000", :red], ["#ff0000", :default]].each do |value|
      assert_equal value, Theme.check_color!(value, name: "Thing bg:")
    end
  end

  def test_check_color_rejects_a_symbol_that_is_not_a_token
    error = assert_raises(ArgumentError) { Theme.check_color!(:nope, name: "Thing bg:") }
    assert_match(/\AThing bg: must be a Theme token/, error.message)
    assert_match(/bar_bg/, error.message)
    assert_match(/got :nope/, error.message)
  end

  # In a sigil option a Symbol means a theme token, so an ANSI name is a
  # mistake there, not a color.
  def test_check_color_rejects_an_ansi_name
    assert_raises(ArgumentError) { Theme.check_color!(:red, name: "Thing bg:") }
  end

  def test_check_color_rejects_malformed_colors
    ["red", "#fff", "#gggggg", ["#ff0000"], ["#ff0000", :nope], ["#fff", :red], 42].each do |value|
      assert_raises(ArgumentError, value.inspect) { Theme.check_color!(value, name: "Thing bg:") }
    end
  end

  # A pair's first element is a hex String, not another color.
  def test_check_color_rejects_a_nested_pair
    assert_raises(ArgumentError) { Theme.check_color!([["#ff0000", :red], :red], name: "Thing bg:") }
  end

  def test_check_color_rejects_a_self_referencing_pair
    pair = []
    pair << pair << :red
    assert_raises(ArgumentError) { Theme.check_color!(pair, name: "Thing bg:") }
  end
end
