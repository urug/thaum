# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/overlay"

# Drives the shipped example through the harness so it can't rot.
class TestOverlayExample < Minitest::Test
  def run_example(&) = Thaum::Test::Harness.run(OverlayApp.new, cols: 50, rows: 15, &)

  def test_d_opens_the_dialog_in_the_middle_with_yes_focused
    run_example do |h|
      h.key("d")

      assert_includes h.text, "Delete everything?"
      assert_equal "Yes", h.focused.label
    end
  end

  def test_the_dialog_dims_what_it_covers_and_not_itself
    run_example do |h|
      h.key("d")
      corner = h.buffer.cell(x: 0, y: 0).style
      inside = h.buffer.cell(x: 25, y: 7).style

      assert corner.dim
      refute inside.dim
    end
  end

  def test_y_concludes_yes
    run_example do |h|
      h.key("d").key("y")

      assert_includes h.text, "Deleted."
      refute_includes h.text, "Delete everything?"
    end
  end

  def test_enter_on_no_concludes_no
    run_example do |h|
      h.key("d").key(:tab).key(:enter)

      assert_includes h.text, "Kept."
    end
  end

  def test_escape_dismisses
    run_example do |h|
      h.key("d").key(:escape)

      assert_includes h.text, "Cancelled."
      refute_predicate h.app, :quit?
    end
  end

  def test_a_click_outside_the_box_dismisses
    run_example do |h|
      h.key("d")
      h.mouse(action: :press, button: :left, x: 0, y: 0)

      assert_includes h.text, "Cancelled."
    end
  end

  def test_a_second_dialog_answers_for_the_first
    run_example do |h|
      h.key("d").key("d")

      assert_includes h.text, "Really sure?"
      h.key("y")

      assert_includes h.text, "Deleted."
      assert_empty h.app.thaum_overlays
    end
  end

  def test_q_quits_only_outside_the_dialog
    run_example do |h|
      h.key("d").key("q")

      refute_predicate h.app, :quit?
      h.key(:escape).key("q")

      assert_predicate h.app, :quit?
    end
  end
end
