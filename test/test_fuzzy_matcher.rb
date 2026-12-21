# frozen_string_literal: true

require "test_helper"

class TestFuzzyMatcher < Minitest::Test
  def matcher(query) = Thaum::FuzzyMatcher.new(query)

  def positions(query, text) = matcher(query).match(text)&.positions

  def ranked(query, items) = matcher(query).filter(items).map(&:item)

  # --- match ---

  def test_matches_query_characters_in_order_and_returns_their_positions
    match = matcher("rb").match("ruby")
    refute_nil match
    assert_equal [0, 2], match.positions
  end

  def test_no_match_when_a_query_character_is_missing
    assert_nil matcher("rz").match("ruby")
  end

  def test_no_match_when_the_characters_are_out_of_order
    assert_nil matcher("br").match("ruby")
  end

  def test_no_match_when_the_query_is_longer_than_the_text
    assert_nil matcher("rubyist").match("ruby")
  end

  def test_empty_query_matches_anything_with_no_positions
    match = matcher("").match("ruby")
    assert_equal [], match.positions
    assert_equal 0, match.score
  end

  def test_empty_query_matches_empty_text
    refute_nil matcher("").match("")
  end

  def test_nonempty_query_does_not_match_empty_text
    assert_nil matcher("a").match("")
  end

  def test_prefers_a_consecutive_run_over_the_first_scattered_characters
    assert_equal [3, 4], positions("ab", "xaxab")
    assert_equal [3, 4], positions("ab", "a xab")
  end

  def test_a_much_better_first_character_beats_a_run
    assert_equal [0, 2], positions("Fb", "Ffb")
    assert_equal [0, 5], positions("Fb", "F xfxb")
  end

  def test_prefers_word_starts
    assert_equal [4], positions("b", "abc bcd")
    assert_equal [4], positions("b", "abc_bcd")
    assert_equal [0, 4], positions("fb", "foo bar fxb")
  end

  def test_camel_case_humps_count_as_word_starts
    assert_equal [0, 6], positions("cs", "CoffeeScript")
    assert_equal [5], positions("s", "classScript")
  end

  # --- case ---

  def test_matching_ignores_case
    assert_equal [0, 1, 2, 3], positions("RUBY", "ruby")
    assert_equal [0, 1, 2, 3], positions("ruby", "RUBY")
  end

  def test_matching_ignores_case_beyond_ascii
    assert_equal [3], positions("É", "café")
    assert_equal [4], positions("ẞ", "straße")
  end

  def test_exact_case_outranks_other_case
    assert_equal %w[Ruby ruby], ranked("R", %w[ruby Ruby])
  end

  # --- multi-byte and wide characters ---

  def test_positions_count_grapheme_clusters_not_bytes_or_codepoints
    # "e" + combining acute is one cluster; 日 and 本 are each one cluster
    # two columns wide.
    assert_equal [4], positions("x", "cafe\u0301x")
    assert_equal [2], positions("語", "日本語")
  end

  def test_composed_and_decomposed_accents_match_each_other
    assert_equal [3], positions("e\u0301", "café")
    assert_equal [3], positions("é", "cafe\u0301")
  end

  # IO.binread and IO#read(n) give BINARY strings; Canvas draws their bytes
  # as UTF-8, so the matcher reads them the same way instead of raising.
  def test_binary_text_and_queries_are_read_as_utf8
    assert_equal [3], positions("é", "caf\xC3\xA9".b)
    assert_equal [3], positions("\xC3\xA9".b, "café")
    assert_nil Thaum::FuzzyMatcher.new("z").match("a\xFFb".b)
  end

  def test_emoji_sequences_are_one_position
    family = "\u{1F468}\u200D\u{1F469}\u200D\u{1F467}"
    assert_equal [2], positions("z", "#{family}az")
  end

  # --- filter and ordering ---

  def test_filter_keeps_only_matching_items
    assert_equal %w[Ruby Rust], ranked("ru", %w[Ruby Python Rust Go])
  end

  def test_filter_reports_each_items_original_index_and_positions
    results = matcher("go").filter(%w[Ruby Go Python])
    assert_equal 1, results.size
    assert_equal 1, results.first.index
    assert_equal "Go", results.first.item
    assert_equal [0, 1], results.first.positions
  end

  def test_filter_ranks_better_matches_first
    assert_equal %w[script_runner scattered_rn], ranked("sr", %w[scattered_rn script_runner])
    assert_equal %w[ab xaxb], ranked("ab", %w[xaxb ab])
  end

  def test_filter_keeps_original_order_between_equal_scores
    # Ruby's sort_by is not stable, and mixing scores is what shows it.
    items = (1..60).map { |n| (n % 3).zero? ? "ab#{n}" : "x#{n}ab" }
    starts, middles = items.partition { |s| s.start_with?("ab") }
    assert_equal starts + middles, ranked("ab", items)
  end

  def test_filter_with_empty_query_keeps_everything_in_order
    assert_equal %w[c a b], ranked("", %w[c a b])
  end

  def test_filter_with_no_matches_is_empty
    assert_empty ranked("zz", %w[Ruby Rust])
  end

  def test_filter_matches_the_items_text_from_a_block_or_to_s
    assert_equal [:ruby], ranked("ub", %i[ruby go])
    results = matcher("ub").filter([{ name: "ruby" }, { name: "go" }]) { |h| h[:name] }
    assert_equal [{ name: "ruby" }], results.map(&:item)
  end

  def test_query_is_frozen_text
    m = matcher(+"ab")
    assert_equal "ab", m.query
    assert_predicate m.query, :frozen?
  end
end
