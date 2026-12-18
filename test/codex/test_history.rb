# frozen_string_literal: true

require_relative "codex_fixtures"

class TestCodexHistory < Minitest::Test
  include CodexFixtures

  def test_every_turn_verb_pushes_the_page_it_leaves
    run_book do |h|
      c = h.app.codex
      c.turn_to(page: :three)
      c.turn_prev
      c.turn_first
      c.turn_last
      c.turn_prev
      c.turn_next

      assert_equal %i[one three two one three two], c.history
    end
  end

  def test_remember_false_turns_without_pushing
    run_book do |h|
      c = h.app.codex

      assert_equal :two, c.turn_to(page: :two, remember: false)
      assert_empty c.history
    end
  end

  def test_back_pops_without_pushing
    run_book do |h|
      c = h.app.codex
      c.turn_to(page: :two)
      c.turn_to(page: :three)

      assert_equal :two, c.back
      assert_equal %i[one], c.history
      assert_equal :one, c.back
      assert_empty c.history
      assert_nil c.back
      assert_equal :one, c.current_page_name
    end
  end

  def test_history_is_capped_at_100_dropping_the_oldest
    run_book(WrappingBook.new) do |h|
      c = h.app.codex
      101.times { c.turn_next }

      assert_equal 100, c.history.size
      # 101 turns from :one: left pages one,two,three,one,...; the first is dropped.
      assert_equal :two, c.history.first
    end
  end

  def test_history_is_a_copy
    run_book do |h|
      h.app.codex.turn_next
      h.app.codex.history.clear

      assert_equal %i[one], h.app.codex.history
    end
  end

  def test_turns_emit_turned_event_after_on_turned
    run_book do |h|
      c = h.app.codex
      c.turn_next
      c.back

      assert_equal [%i[one two], %i[two one]], c.turns
      assert_equal([%i[one two], %i[two one]], h.app.turned_events.map { |e| [e.from, e.to] })
    end
  end

  def test_back_skips_entries_for_the_page_already_shown
    run_book do |h|
      c = h.app.codex
      c.turn_to(page: :two)
      c.turn_to(page: :one, remember: false)

      assert_nil c.back
      assert_empty c.history
      assert_equal 2, h.app.turned_events.size # the two turns, nothing for back

      c.turn_to(page: :three)
      c.turn_to(page: :two)
      c.turn_to(page: :three, remember: false)

      assert_equal :one, c.back
      assert_empty c.history
      assert_equal %i[three one], [h.app.turned_events.last.from, h.app.turned_events.last.to]
    end
  end
end
