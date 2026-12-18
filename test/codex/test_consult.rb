# frozen_string_literal: true

require_relative "codex_fixtures"

class TestCodexConsult < Minitest::Test
  include CodexFixtures

  class Shop
    include Thaum::Codex

    %i[home order customers new_customer invoice].each do |name|
      page(name) { CodexFixtures::Label.new(name.to_s) }
    end
  end

  def run_shop(&)
    run_book(Shop.new) do |h|
      h.app.codex.turn_to(page: :order)
      yield h, h.app.codex
    end
  end

  # The design's "two levels, inner cancelled" example, step by step.
  def test_nested_consult_with_inner_cancelled_by_back
    run_shop do |_h, c|
      calls = []
      assert_equal :customers, c.consult(page: :customers) { |v| calls << [:a, v] }
      assert_equal %i[home order], c.history
      assert_predicate c, :consulting?

      c.consult(page: :new_customer) { |v| calls << [:b, v] }

      assert_equal %i[home order customers], c.history

      assert_equal :customers, c.back
      assert_equal %i[home order], c.history
      assert_empty calls

      assert_equal :order, c.answer(:alice)
      assert_equal %i[home], c.history
      assert_equal :order, c.current_page_name
      assert_equal [%i[a alice]], calls
      refute_predicate c, :consulting?
    end
  end

  # The design's abandonment example.
  def test_turning_away_abandons_the_trip
    run_shop do |h, c|
      calls = []
      c.consult(page: :customers, on_cancel: -> { calls << :cancelled }) { |v| calls << [:a, v] }
      c.turn_to(page: :invoice)

      assert_equal [:cancelled], calls
      assert_equal :invoice, c.current_page_name
      refute_predicate c, :consulting?

      c.turn_to(page: :customers)

      assert_nil c.answer(:bob)
      assert_equal [:cancelled], calls
      assert_equal :customers, c.current_page_name
      assert_empty h.app.events.grep(Thaum::Codex::Answer)
    end
  end

  def test_turn_to_a_page_down_the_stack_cancels_only_trips_above_it
    run_shop do |_h, c|
      calls = []
      c.consult(page: :customers, on_cancel: -> { calls << :outer }) { calls << :outer_answer }
      c.consult(page: :new_customer, on_cancel: -> { calls << :inner }) { calls << :inner_answer }
      c.turn_to(page: :customers)

      assert_equal [:inner], calls
      assert_predicate c, :consulting?
      c.answer(1)

      assert_equal %i[inner outer_answer], calls
      assert_equal :order, c.current_page_name
    end
  end

  def test_turning_outside_the_stack_cancels_every_trip_innermost_first
    run_shop do |_h, c|
      calls = []
      c.consult(page: :customers, on_cancel: -> { calls << :outer }) { nil }
      c.consult(page: :new_customer, on_cancel: -> { calls << :inner }) { nil }
      c.turn_first

      assert_equal %i[inner outer], calls
      refute_predicate c, :consulting?
    end
  end

  def test_order_verbs_cancel_the_trip
    run_shop do |_h, c|
      cancelled = 0
      c.consult(page: :customers, on_cancel: -> { cancelled += 1 }) { nil }
      c.turn_next

      assert_equal 1, cancelled
      assert_equal :new_customer, c.current_page_name
    end
  end

  def test_on_cancel_runs_after_the_turn_settles_and_may_turn_again
    run_shop do |h, c|
      seen = nil
      c.consult(page: :customers, on_cancel: lambda {
        seen = [c.current_page_name, h.app.turned_events.last.to]
        c.turn_to(page: :home)
      }) { nil }
      c.turn_to(page: :invoice)

      assert_equal %i[invoice invoice], seen
      assert_equal :home, c.current_page_name
      assert_equal %i[home order customers invoice], c.history
    end
  end

  def test_answer_turns_back_emits_and_then_calls_the_block
    run_shop do |h, c|
      order = []
      c.define_singleton_method(:on_turned) { |from:, to:| order << [:hook, from, to] }
      c.consult(page: :customers) { |v| order << [:block, v, h.app.turned_events.last.to] }
      order.clear
      c.answer(:carol)

      assert_equal [%i[hook customers order], %i[block carol order]], order
    end
  end

  def test_answer_restores_saved_history_even_past_the_cap
    run_book(WrappingBook.new) do |h|
      c = h.app.codex
      100.times { c.turn_next }
      saved = c.history
      c.consult(page: :three) { nil }

      refute_equal saved, c.history
      c.answer(nil)

      assert_equal saved, c.history
      assert_equal 100, saved.size
    end
  end

  def test_consult_in_place_neither_turns_nor_emits
    run_shop do |h, c|
      got = []
      before = h.app.turned_events.size

      assert_nil c.consult(page: :order) { |v| got << v }
      assert_predicate c, :consulting?
      assert_equal %i[home], c.history
      assert_nil c.answer(:dave)
      assert_equal [:dave], got
      assert_equal :order, c.current_page_name
      assert_equal before, h.app.turned_events.size
    end
  end

  def test_back_from_an_in_place_trip_cancels_and_stays
    run_shop do |h, c|
      calls = []
      before = h.app.turned_events.size
      c.consult(page: :order, on_cancel: -> { calls << :cancelled }) { calls << :answered }

      assert_nil c.back
      assert_equal [:cancelled], calls
      assert_equal :order, c.current_page_name
      assert_equal %i[home], c.history
      assert_equal before, h.app.turned_events.size
      refute_predicate c, :consulting?
    end
  end

  def test_back_from_a_consulted_page_emits_turned_event
    run_shop do |h, c|
      c.consult(page: :customers) { nil }
      c.back

      assert_equal %i[customers order], [h.app.turned_events.last.from, h.app.turned_events.last.to]
    end
  end

  def test_consult_unknown_page_raises
    run_shop do |_h, c|
      assert_raises(Thaum::MissingPageError) { c.consult(page: :nope) { nil } }
      refute_predicate c, :consulting?
    end
  end
end
