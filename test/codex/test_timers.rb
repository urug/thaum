# frozen_string_literal: true

require_relative "codex_fixtures"

# A page turned away has unmounted, so it schedules nothing until it is
# turned back to: a timer it asked for meanwhile would otherwise sit frozen
# and run on the next visit.
class TestCodexTimers < Minitest::Test
  include CodexFixtures

  def test_a_page_turned_away_schedules_nothing
    run_book do |h|
      page = h.app.codex.current_page
      h.app.codex.turn_to(page: :two)
      fired = false
      timer = nil
      err = capture_io { timer = page.after(0.5) { fired = true } }.last
      h.app.codex.turn_to(page: :one)
      h.tick(delta: 1.0)

      refute fired, "a timer scheduled on a turned-away page ran when the page came back"
      assert_predicate timer, :cancelled?
      assert_match(/CodexFixtures::Label#after scheduled nothing/, err)
    end
  end
end
