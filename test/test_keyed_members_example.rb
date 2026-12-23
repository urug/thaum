# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/keyed_members"

# Drives the shipped example through the harness so it can't rot.
class TestKeyedMembersExample < Minitest::Test
  def run_example(&)
    Thaum::Test::Harness.run(KeyedMembersApp.new, cols: 40, rows: 10, &)
  end

  # The second TextInput on screen (the first is the name field).
  def advanced_field(app) = app.thaum_leaf_sigils.grep(Thaum::TextInput)[1]

  def test_advanced_text_survives_hide_resize_and_show
    run_example do |h|
      h.key("a", ctrl: true)
      h.app.focus(advanced_field(h.app))
      h.type("verbose")

      h.key("a", ctrl: true)
      refute_includes h.text, "verbose"

      h.resize(50, 12)
      h.key("a", ctrl: true)

      assert_equal "verbose", advanced_field(h.app).value
      assert_includes h.text, "verbose"
    end
  end

  def test_deleting_a_row_unmounts_its_button
    run_example do |h|
      row = h.app.thaum_leaf_sigils.find { |s| s.is_a?(Thaum::Button) && s.label == "pears" }
      h.app.focus(row)
      h.key(:enter)

      refute row.thaum_mounted
      refute_includes h.text, "pears"
      assert_equal(%w[apples plums], h.app.records.map { |r| r[:name] })
    end
  end

  def test_enter_in_the_name_field_reports_through_the_lookup
    run_example do |h|
      h.type("Ada").key(:enter)

      assert_includes h.text, "name=Ada"
    end
  end

  def test_escape_quits
    run_example do |h|
      h.key(:escape)

      refute_predicate h, :running?
    end
  end
end
