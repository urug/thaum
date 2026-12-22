# frozen_string_literal: true

require "test_helper"

# Thaum's own "unhandled exception" and "input reader stopped" lines redact
# quoted literals in the message: Ruby's built-in errors quote the value that
# failed, and that value is often what the user typed.
class TestExceptionRedaction < Minitest::Test
  SECRET = "hunter2 secret"

  def redacted(error) = Thaum::Log.format_exception(error, redact: true)

  def raised
    yield
  rescue StandardError => e
    e
  end

  def test_double_quoted_values_become_their_length
    line = redacted(raised { Integer(SECRET) })

    assert_equal "ArgumentError: invalid value for Integer(): String[14]", line.lines.first.chomp
  end

  def test_the_length_is_of_the_value_not_its_escaped_form
    line = redacted(raised { {}.fetch("a\nb\"c") })

    assert_equal "KeyError: key not found: String[5]", line.lines.first.chomp
  end

  def test_single_quoted_values_are_redacted
    line = redacted(RuntimeError.new("unexpected character: '#{SECRET}' at line 1"))

    assert_equal "RuntimeError: unexpected character: String[14] at line 1", line
  end

  def test_apostrophes_inside_words_are_not_quotes
    line = redacted(RuntimeError.new("can't parse 'x', don't retry"))

    assert_equal "RuntimeError: can't parse String[1], don't retry", line
  end

  # Ruby 3.4+ quotes the name 'like_this', 3.3 and earlier `like_this'.
  def test_name_errors_keep_the_name_they_are_about
    line = redacted(raised { SECRET.no_such_method }).lines.first

    assert_match(/\ANoMethodError: undefined method [`']no_such_method' for /, line)
    refute_includes line, SECRET
  end

  # Ruby 3.2 puts the receiver's inspect in a NoMethodError's message.
  def test_name_errors_redact_quoted_values_other_than_the_name
    error = NoMethodError.new("undefined method `no_such' for \"#{SECRET}\":String", :no_such)

    assert_equal "NoMethodError: undefined method `no_such' for String[14]:String", redacted(error)
  end

  def test_an_apostrophe_inside_a_quoted_value_does_not_end_it
    line = redacted(RuntimeError.new("unexpected token at 'it's #{SECRET}'"))

    assert_equal "RuntimeError: unexpected token at String[19]", line
  end

  def test_a_single_quoted_value_spanning_lines_is_redacted
    assert_equal "RuntimeError: bad String[20]", redacted(RuntimeError.new("bad 'first\n#{SECRET}'"))
  end

  def test_an_escaped_quote_does_not_end_a_single_quoted_value
    assert_equal "RuntimeError: bad String[20]", redacted(RuntimeError.new("bad 'abc\\' #{SECRET}'"))
  end

  def test_non_ascii_letters_count_as_part_of_a_word
    assert_equal "RuntimeError: bad String[20]", redacted(RuntimeError.new("bad 'l'été #{SECRET}'"))
    assert_equal "RuntimeError: Zoë's String[1]", redacted(RuntimeError.new("Zoë's 'x'"))
  end

  def test_a_message_with_invalid_utf8_is_still_redacted
    line = redacted(RuntimeError.new(String.new("bad \"#{SECRET}\xFF\"", encoding: Encoding::UTF_8)))

    assert_equal "RuntimeError: bad String[15]", line
  end

  class OddMessageError < StandardError
    def message = 42
  end

  class BrokenMessageError < StandardError
    def message = raise(ArgumentError, "no message")
  end

  def test_a_message_that_raises_becomes_a_placeholder
    assert_equal "TestExceptionRedaction::BrokenMessageError: [message redacted]", redacted(BrokenMessageError.new)
  end

  def test_a_message_that_is_not_a_string
    assert_equal "TestExceptionRedaction::OddMessageError: 42", redacted(OddMessageError.new)
  end

  def test_symbols_and_numbers_are_kept
    assert_equal "KeyError: key not found: :name", redacted(raised { {}.fetch(:name) }).lines.first.chomp
  end

  def test_the_backtrace_is_kept
    error = RuntimeError.new("bad \"#{SECRET}\"")
    error.set_backtrace(["app.rb:1:in 'submit'"])

    assert_equal "RuntimeError: bad String[14]\n    app.rb:1:in 'submit'", redacted(error)
  end

  def test_without_redact_the_message_is_unchanged
    assert_includes Thaum::Log.format_exception(raised { Integer(SECRET) }), SECRET
  end
end
