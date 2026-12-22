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

  def test_name_errors_keep_their_message
    line = redacted(raised { SECRET.no_such_method })

    assert_equal "NoMethodError: undefined method 'no_such_method' for an instance of String",
                 line.lines.first.chomp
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
