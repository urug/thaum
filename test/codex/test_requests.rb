# frozen_string_literal: true

require_relative "codex_fixtures"

class TestCodexRequests < Minitest::Test
  include CodexFixtures

  # A page that navigates by emitting request events through Thaum::Codex::Navigation.
  class Navigator < CodexFixtures::Label
    include Thaum::Codex::Navigation

    attr_reader :answers

    KEYS = { "n" => :turn_next, "p" => :turn_prev, "f" => :turn_first, "l" => :turn_last, "b" => :back }.freeze

    def on_key(event)
      return public_send(KEYS[event.key]) if KEYS.key?(event.key)

      case event.key
      when "t" then turn_to(page: :three)
      when "r" then turn_to(page: :three, remember: false)
      when "c" then consult(page: :picker, on_cancel: -> { record(:cancelled) }) { |v| record(v) }
      when "a" then answer(:picked)
      else emit event
      end
    end

    def record(value) = (@answers ||= []) << value
  end

  class Pages
    include Thaum::Codex

    page(:one)    { Navigator.new("one") }
    page(:two)    { Navigator.new("two") }
    page(:three)  { Navigator.new("three") }
    page(:picker) { Navigator.new("picker") }

    # An override that neither handles nor forwards Codex requests.
    attr_reader :seen

    def on_event(event)
      (@seen ||= []) << event
      emit event
    end
  end

  def run_pages(&) = run_book(Pages.new, &)

  def press(h, key)
    h.app.focus(h.app.codex.current_page)
    h.key(key)
  end

  def test_page_helpers_drive_the_order_verbs_and_back
    run_pages do |h|
      c = h.app.codex
      press(h, "n")

      assert_equal :two, c.current_page_name
      press(h, "l")

      assert_equal :picker, c.current_page_name
      press(h, "p")

      assert_equal :three, c.current_page_name
      press(h, "f")

      assert_equal :one, c.current_page_name
      press(h, "b")

      assert_equal :three, c.current_page_name
    end
  end

  def test_turn_to_request_honours_remember
    run_pages do |h|
      press(h, "t")

      assert_equal %i[one], h.app.codex.history
      press(h, "r") # already on :three: no-op
      h.app.codex.turn_first
      press(h, "r")

      assert_equal %i[one three], h.app.codex.history
    end
  end

  def test_consult_and_answer_by_request
    run_pages do |h|
      c = h.app.codex
      one = c.current_page
      press(h, "c")

      assert_equal :picker, c.current_page_name
      press(h, "a")

      assert_equal :one, c.current_page_name
      assert_equal [:picked], one.answers
    end
  end

  def test_request_events_are_consumed_and_never_reach_on_event_or_the_app
    run_pages do |h|
      press(h, "n")
      press(h, "c")
      press(h, "a")

      assert_nil h.app.codex.seen&.grep(Thaum::Codex::TurnNext)&.first
      assert_empty h.app.events.grep_v(Thaum::Codex::TurnedEvent)
    end
  end

  def test_answer_with_no_consult_open_propagates_to_the_app
    run_pages do |h|
      press(h, "a")
      answers = h.app.events.grep(Thaum::Codex::Answer)

      assert_equal [:picked], answers.map(&:value)
      assert_equal answers, h.app.codex.seen.grep(Thaum::Codex::Answer)
    end
  end

  def test_unknown_page_request_is_reported_not_raised_into_the_run_loop
    run_pages do |h|
      _out, err = capture_io do
        h.app.codex.current_page.emit(Thaum::Codex::TurnTo.new(page: :nope))
      end

      assert_match(/MissingPageError/, err)
      assert_equal :one, h.app.codex.current_page_name
    end
  end

  # --- nesting ---

  class Inner
    include Thaum::Codex

    page(:x) { Navigator.new("x") }
    page(:y) { Navigator.new("y") }
  end

  class Outer
    include Thaum::Codex

    page(:home)  { Navigator.new("home") }
    page(:inner) { Inner.new }
    page(:last)  { Navigator.new("last") }
  end

  def test_requests_go_to_the_innermost_codex
    run_book(Outer.new) do |h|
      outer = h.app.codex
      outer.turn_to(page: :inner)
      inner = outer.current_page
      h.app.focus(inner.current_page)
      h.key("n")

      assert_equal :y, inner.current_page_name
      assert_equal :inner, outer.current_page_name
      assert_same inner.current_page, h.focused
      # The inner TurnedEvent bubbles through the outer Codex to the App.
      assert_includes h.app.turned_events.map { |e| [e.from, e.to] }, %i[x y]
    end
  end

  def test_answer_with_no_inner_consult_reaches_the_outer_consult
    run_book(Outer.new) do |h|
      outer = h.app.codex
      got = nil
      outer.consult(page: :inner) { |v| got = v }
      h.app.focus(outer.current_page.current_page)
      h.key("a")

      assert_equal :picked, got
      assert_equal :home, outer.current_page_name
    end
  end

  def test_a_trip_waits_while_its_codex_is_out_of_sight
    run_book(Outer.new) do |h|
      outer = h.app.codex
      outer.turn_to(page: :inner)
      inner = outer.current_page
      got = nil
      inner.consult(page: :y) { |v| got = v }
      outer.turn_to(page: :home)

      refute inner.thaum_mounted
      assert_predicate inner, :consulting?
      outer.back

      assert_equal :y, inner.current_page_name
      assert_equal :x, inner.answer(:later)
      assert_equal :later, got
      assert_equal %i[home], outer.history
    end
  end

  # --- lifecycle ---

  class Ticker < CodexFixtures::Label
    attr_reader :ticks, :typed

    def on_mount
      super
      every(0.1) { @ticks = (@ticks || 0) + 1 }
    end

    def on_key(event) = (@typed = "#{@typed}#{event.key}")
  end

  class Ticking
    include Thaum::Codex

    page(:ticker) { Ticker.new("ticker") }
    page(:other)  { CodexFixtures::Label.new("other") }
  end

  def test_hidden_pages_unmount_stop_timers_and_keep_state
    run_book(Ticking.new) do |h|
      c = h.app.codex
      ticker = c.current_page
      h.app.focus(ticker)
      h.type("hi")
      2.times { h.tick }

      assert_equal 2, ticker.ticks
      c.turn_to(page: :other)
      3.times { h.tick }

      assert_equal 1, ticker.unmounts
      assert_equal 2, ticker.ticks
      c.back
      h.tick

      assert_same ticker, c.current_page
      assert_equal 2, ticker.mounts
      assert_equal 3, ticker.ticks
      assert_equal "hi", ticker.typed
    end
  end

  def test_on_turned_runs_before_the_turned_event_is_emitted
    run_book do |h|
      c = h.app.codex
      seen = nil
      c.define_singleton_method(:on_turned) { |**| seen = h.app.turned_events.size }
      c.turn_next

      assert_equal 0, seen
      assert_equal 1, h.app.turned_events.size
    end
  end
end
