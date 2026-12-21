# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/octagram_picker"

# The Picker turns TextInput's Submitted into its own SelectedEvent; with
# nothing to pick it falls through to on_event, which passes Submitted up.
class TestOctagramPickerExample < Minitest::Test
  def test_enter_on_a_match_picks_it
    app = PickerApp.new
    Thaum::Test::Harness.run(app, cols: 80, rows: 12) do |h|
      h.type("rub").key(:enter)
    end

    assert_equal "Ruby", app.result
  end

  def test_enter_with_no_match_passes_submitted_on_up
    app = PickerApp.new
    _, err = capture_io do
      Thaum::Test::Harness.run(app, cols: 80, rows: 12) { |h| h.type("zzz").key(:enter) }
    end

    assert_nil app.result
    assert_includes err, "unhandled event: Thaum::TextInput::SubmittedEvent"
  end
end
