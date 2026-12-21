# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/todo"

class TestTodoExample < Minitest::Test
  def with_two_items
    Thaum::Test::Harness.run(TodoApp.new, cols: 80, rows: 24) do |h|
      h.type("a").key(:enter).type("b").key(:enter)
      yield h
    end
  end

  def test_up_at_the_top_of_the_list_falls_through_and_moves_focus_back_to_the_input
    with_two_items do |h|
      h.key(:down)

      assert_kind_of TodoList, h.focused
      h.key(:down).key(:up)

      assert_equal 0, h.focused.cursor
      h.key(:up)

      assert_kind_of Thaum::TextInput, h.focused
    end
  end

  def test_modified_arrow_does_not_move_the_cursor
    with_two_items do |h|
      h.key(:down)
      h.key(:down, ctrl: true)

      assert_equal 0, h.focused.cursor
    end
  end

  def test_tab_and_shift_tab_cycle_through_input_list_and_quit
    with_two_items do |h|
      h.key(:tab)

      assert_kind_of TodoList, h.focused
      h.key(:tab)

      assert_kind_of ActionButton, h.focused
      h.key(:tab)

      assert_kind_of Thaum::TextInput, h.focused
      h.key(:tab, shift: true)

      assert_kind_of ActionButton, h.focused
    end
  end

  def test_enter_on_the_quit_button_quits
    with_two_items do |h|
      h.key(:tab).key(:tab).key(:enter)

      refute_predicate h, :running?
    end
  end

  def test_space_toggles_and_delete_removes_the_focused_item
    with_two_items do |h|
      h.key(:down).key(" ")

      assert_predicate h.focused.items.first, :done
      h.key(:delete)

      assert_equal ["b"], h.focused.items.map(&:text)
    end
  end
end
