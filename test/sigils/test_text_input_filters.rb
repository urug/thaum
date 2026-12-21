# frozen_string_literal: true

require "test_helper"

# accept: and max_length: guard what typing and pasting can put in the
# field. They don't touch a value set by the program (new, clear).
class TestTextInputFilters < Minitest::Test
  def key(name, **) = Thaum::KeyEvent.new(key: name, **)
  def paste(text) = Thaum::PasteEvent.new(text: text)

  def recording(input)
    emitted = []
    input.define_singleton_method(:emit) { |e| emitted << e }
    emitted
  end

  def type(input, text) = text.each_grapheme_cluster { |c| input.on_key(key(c)) }

  # --- accept: ---

  def test_accept_regexp_drops_typed_characters_it_does_not_match
    input = Thaum::TextInput.new(accept: /\d/)
    emitted = recording(input)
    type(input, "1a2")

    assert_equal "12", input.value
    assert_equal 2, input.cursor
    assert_equal %w[1 12], emitted.map(&:value), "a rejected key changes nothing, bubbles nothing"
  end

  def test_accept_callable_gets_each_grapheme_cluster
    seen = []
    input = Thaum::TextInput.new(accept: ->(c) { (seen << c).last != "👍🏽" })
    type(input, "a👍🏽b")

    assert_equal %w[a 👍🏽 b], seen
    assert_equal "ab", input.value
  end

  def test_accept_drops_rejected_characters_from_a_paste_and_keeps_the_rest
    input = Thaum::TextInput.new(value: "0", accept: /\d/)
    emitted = recording(input)
    input.on_paste(paste("555-01\n23"))

    assert_equal "05550123", input.value
    assert_equal 8, input.cursor
    assert_equal ["05550123"], emitted.map(&:value)
  end

  def test_a_paste_accept_rejects_entirely_changes_nothing
    input = Thaum::TextInput.new(value: "1", accept: /\d/)
    emitted = recording(input)
    input.on_paste(paste("abc"))

    assert_equal "1", input.value
    assert_empty emitted
  end

  def test_accept_leaves_a_programmatic_value_alone
    assert_equal "abc", Thaum::TextInput.new(value: "abc", accept: /\d/).value
  end

  def test_accept_must_be_a_regexp_or_callable
    ["0-9", 1, :digit].each do |bad|
      error = assert_raises(ArgumentError) { Thaum::TextInput.new(accept: bad) }
      assert_match(/accept must be a Regexp or respond to call/, error.message)
    end
  end

  # --- max_length: ---

  def test_typing_stops_at_max_length
    input = Thaum::TextInput.new(max_length: 3)
    emitted = recording(input)
    type(input, "abcd")

    assert_equal "abc", input.value
    assert_equal 3, emitted.size
  end

  def test_max_length_counts_grapheme_clusters
    input = Thaum::TextInput.new(max_length: 2)
    type(input, "👍🏽あx")

    assert_equal "👍🏽あ", input.value
  end

  def test_paste_is_cut_to_fit_max_length
    input = Thaum::TextInput.new(value: "ad", max_length: 5)
    input.on_key(key(:left))
    input.on_paste(paste("bcXYZ"))

    assert_equal "abcXd", input.value
    assert_equal 4, input.cursor
  end

  # max_length counts the clusters the value ends up with, so a combining
  # mark that completes the last cluster still fits in a full field.
  def test_a_mark_that_completes_a_cluster_fits_a_full_field
    input = Thaum::TextInput.new(value: "e", max_length: 1)
    input.on_key(key("\u0301"))

    assert_equal "e\u0301", input.value
  end

  def test_paste_counts_clusters_after_joining_its_neighbors
    input = Thaum::TextInput.new(value: "e", max_length: 2)
    input.on_paste(paste("\u0301xy"))

    assert_equal "e\u0301x", input.value
  end

  def test_full_field_ignores_a_paste
    input = Thaum::TextInput.new(value: "ab", max_length: 2)
    emitted = recording(input)
    input.on_paste(paste("c"))

    assert_equal "ab", input.value
    assert_empty emitted
  end

  def test_programmatic_value_may_exceed_max_length_and_still_be_edited_down
    input = Thaum::TextInput.new(value: "abcd", max_length: 2)
    type(input, "e")
    input.on_key(key(:backspace))

    assert_equal "abc", input.value
  end

  def test_max_length_must_be_a_positive_integer
    [0, -1, 2.5, "4"].each do |bad|
      error = assert_raises(ArgumentError) { Thaum::TextInput.new(max_length: bad) }
      assert_match(/max_length must be a positive Integer/, error.message)
    end
  end

  def test_accept_and_max_length_together
    input = Thaum::TextInput.new(accept: /\d/, max_length: 3)
    input.on_paste(paste("1a2b3c4"))

    assert_equal "123", input.value
  end
end
