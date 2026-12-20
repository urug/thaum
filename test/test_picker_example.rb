# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/picker"

# Drives the shipped example through the harness so it can't rot.
class TestPickerExample < Minitest::Test
  def harness(&) = Thaum::Test::Harness.run(PickerApp.new, cols: 60, rows: 8, &)

  def test_typing_narrows_and_enter_picks_by_the_apps_own_index
    harness do |h|
      h.type("crys")

      assert_includes h.text, "/crys"
      assert_includes h.text, "Crystal"
      refute_includes h.text, "Ruby"
      h.key(:enter)

      assert_equal "Crystal (#9 of #{LANGUAGES.length})", h.app.result
      refute_predicate h, :running?
    end
  end

  def test_escape_clears_the_filter_and_a_second_escape_quits
    harness do |h|
      h.type("zzz")

      assert_includes h.text, "no matches"
      h.key(:escape)

      assert_predicate h, :running?
      assert_includes h.text, "Haskell", "the whole list is back"
      h.key(:escape)

      refute_predicate h, :running?
      assert_nil h.app.result
    end
  end
end
