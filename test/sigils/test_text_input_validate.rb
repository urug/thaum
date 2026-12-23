# frozen_string_literal: true

require "test_helper"
require "thaum/minitest"

# validate: is a callable that judges the whole value: nil or true means
# valid, a String is the reason it isn't, and false is invalid with no
# reason given. valid? and error answer for the current value; render draws
# an invalid value in theme.error_fg.
class TestTextInputValidate < Minitest::Test
  EMAIL = ->(v) { "must contain @" unless v.include?("@") }

  def theme = Thaum::Themes[:catppuccin_mocha]

  def render(input, width: 10)
    buffer = Thaum::Rendering::Buffer.new(width: width, height: 1)
    canvas = Thaum::Rendering::Canvas.new(buffer: buffer, rect: Thaum::Rect.new(x: 0, y: 0, width: width, height: 1))
    input.render(canvas: canvas, theme: theme)
    buffer
  end

  def test_without_a_validator_every_value_is_valid
    input = Thaum::TextInput.new(value: "x")

    assert_predicate input, :valid?
    assert_nil input.error
  end

  def test_a_string_is_the_reason_the_value_is_invalid
    input = Thaum::TextInput.new(value: "ada", validate: EMAIL)

    refute_predicate input, :valid?
    assert_equal "must contain @", input.error
  end

  def test_editing_to_a_valid_value_clears_the_error
    input = Thaum::TextInput.new(value: "ada", validate: EMAIL)
    input.on_key(Thaum::KeyEvent.new(key: "@"))

    assert_predicate input, :valid?
    assert_nil input.error
  end

  def test_true_is_valid_and_false_is_invalid_with_no_reason
    input = Thaum::TextInput.new(value: "ab", validate: ->(v) { v.length > 2 })

    refute_predicate input, :valid?
    assert_nil input.error
    input.on_key(Thaum::KeyEvent.new(key: "c"))

    assert_predicate input, :valid?
  end

  def test_the_validator_sees_the_real_value_of_a_masked_field
    input = Thaum::TextInput.new(value: "secret", mask: "*", validate: ->(v) { "short" if v.length < 8 })

    assert_equal "short", input.error
  end

  def test_the_validator_runs_on_each_ask_so_it_can_read_other_state
    password = Thaum::TextInput.new(value: "abc")
    confirm  = Thaum::TextInput.new(value: "abc", validate: ->(v) { "doesn't match" unless v == password.value })

    assert_predicate confirm, :valid?
    password.on_key(Thaum::KeyEvent.new(key: "d"))

    assert_equal "doesn't match", confirm.error
  end

  def test_an_invalid_value_is_drawn_in_the_error_color
    buffer = render(Thaum::TextInput.new(value: "ada", validate: EMAIL))

    assert_equal theme.error_fg, buffer.cell(x: 0, y: 0).style.fg
    assert_equal theme.input_bg, buffer.cell(x: 0, y: 0).style.bg
    assert_snapshot(actual: buffer.to_ansi_snapshot, name: "text_input/invalid")
  end

  def test_a_valid_value_is_drawn_in_the_normal_color
    buffer = render(Thaum::TextInput.new(value: "a@b", validate: EMAIL))

    assert_equal theme.fg, buffer.cell(x: 0, y: 0).style.fg
  end

  def test_an_invalid_masked_value_draws_its_mask_in_the_error_color
    buffer = render(Thaum::TextInput.new(value: "ada", mask: "*", validate: EMAIL))

    assert_equal "***", buffer.row_text(y: 0).rstrip
    assert_equal theme.error_fg, buffer.cell(x: 0, y: 0).style.fg
  end

  def test_an_empty_invalid_field_still_shows_its_placeholder_muted
    buffer = render(Thaum::TextInput.new(placeholder: "Email", validate: EMAIL))

    assert_equal "Email", buffer.row_text(y: 0).rstrip
    assert_equal theme.muted_fg, buffer.cell(x: 0, y: 0).style.fg
  end

  def test_validate_must_respond_to_call
    error = assert_raises(ArgumentError) { Thaum::TextInput.new(validate: /@/) }
    assert_match(/validate must respond to call/, error.message)
  end

  def test_a_validator_returning_anything_else_raises_without_showing_the_value
    input = Thaum::TextInput.new(value: "hunter2", mask: "*", validate: ->(_) { 42 })
    error = assert_raises(TypeError) { input.valid? }

    assert_match(/validate must return nil, true, false or a String, got Integer/, error.message)
    refute_includes error.message, "hunter2"
  end
end
