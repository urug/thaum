# frozen_string_literal: true

require_relative "codex_fixtures"

class TestCodexFocus < Minitest::Test
  include CodexFixtures

  class Form
    include Thaum::Octagram

    attr_reader :first, :second
    attr_accessor :show_second

    def initialize(name)
      @first  = Thaum::Button.new(label: "#{name}1")
      @second = Thaum::Button.new(label: "#{name}2")
      @show_second = true
    end

    def partition
      vertical do
        region(height: 1) { @first }
        region(height: 1) { @second } if show_second
      end
    end
  end

  # Turns its Codex as soon as it mounts (a turn requested mid-repartition).
  class Redirect < CodexFixtures::Label
    def initialize(go)
      super("redirect")
      @go = go
    end

    def on_mount
      super
      go = @go
      @go = nil
      go&.call
    end
  end

  class Forms
    include Thaum::Codex

    page(:a) { Form.new("a") }
    page(:b) { Form.new("b") }
    page(:redirect) { Redirect.new(-> { turn_to(page: :b) }) }
  end

  def run_forms(&) = run_book(Forms.new, &)

  # A page that includes Layout without Octagram is not a Member, so it
  # can't be placed: the turn to it fails and the Codex stays where it was.
  class LayoutOnlyPair
    include Thaum::Layout

    def partition = vertical { region(height: 1) { Thaum::Checkbox.new(label: "one") } }
  end

  class LayoutOnlyPages
    include Thaum::Codex

    page(:b) { Form.new("b") }
    page(:a) { Form.new("a") }
    page(:pair) { LayoutOnlyPair.new }
  end

  def test_a_turn_to_a_layout_only_page_fails_and_keeps_the_current_page
    run_book(LayoutOnlyPages.new) do |h|
      c = h.app.codex
      page = c.current_page
      h.app.focus(page.second)

      _, err = capture_io { c.turn_to(page: :pair) }

      assert_match(/LayoutOnlyPair includes Thaum::Layout without Thaum::Octagram/, err)
      refute_match(/NoMethodError/, err)
      assert_equal :b, c.current_page_name
      assert_same page.second, h.focused

      # The failed page stays built; a later turn must not trip over it.
      _, err = capture_io do
        c.turn_to(page: :a)
        c.back
      end
      refute_match(/NoMethodError/, err)
      assert_same page.second, h.focused
    end
  end

  def test_focus_moves_into_the_incoming_page_and_is_restored_on_return
    run_forms do |h|
      c = h.app.codex
      a = c.current_page
      h.app.focus(a.second)
      c.turn_to(page: :b)

      assert_same c.current_page.first, h.focused
      c.back

      assert_same a.second, h.focused
    end
  end

  def test_chrome_never_gets_a_passing_focus_on_a_turn
    run_forms do |h|
      c = h.app.codex
      h.app.focus(c.current_page.second)
      before = h.app.chrome.focuses
      c.turn_to(page: :b)

      assert_equal before, h.app.chrome.focuses
    end
  end

  def test_focus_in_the_chrome_stays_in_the_chrome
    run_forms do |h|
      h.app.focus(h.app.chrome)
      h.app.codex.turn_to(page: :b)

      assert_same h.app.chrome, h.focused
    end
  end

  def test_a_remembered_sigil_that_is_gone_falls_back_to_the_first_focusable
    run_forms do |h|
      c = h.app.codex
      a = c.current_page
      h.app.focus(a.second)
      c.turn_to(page: :b)
      a.show_second = false
      c.back

      assert_same a.first, h.focused
    end
  end

  def test_turn_requested_from_a_page_on_mount_still_lands_in_the_final_page
    run_forms do |h|
      c = h.app.codex
      h.app.focus(c.current_page.second)
      c.turn_to(page: :redirect)

      assert_equal :b, c.current_page_name
      assert_same c.current_page.first, h.focused
    end
  end

  def test_turn_under_an_overlay_restores_into_the_incoming_page_when_it_ends
    run_forms do |h|
      c = h.app.codex
      h.app.focus(c.current_page.second)
      overlay = TestSupport::PlacedOverlay.new(CodexFixtures::Label.new("overlay"), width: 8)
      h.app.summon(overlay)
      c.turn_to(page: :b)
      overlay.dismiss

      assert_same c.current_page.first, h.focused
    end
  end

  # The Codex claims nothing (the page is still shown), so the page, the
  # innermost Octagram that held a2, gets focus at its initial_focus, rather
  # than focus leaving for the next Sigil in Tab order, the chrome (ADR 0003).
  def test_a_page_dropping_its_own_focused_sigil_keeps_focus_on_the_page
    run_forms do |h|
      c = h.app.codex
      a = c.current_page
      h.app.focus(a.second)
      a.show_second = false
      a.repartition

      assert_nil c.thaum_claim_focus(a.second)
      assert_same a.first, h.focused
    end
  end

  def test_a_redirect_from_on_mount_notifies_in_navigation_order
    run_forms do |h|
      c = h.app.codex
      turns = []
      c.define_singleton_method(:on_turned) { |from:, to:| turns << [from, to] }
      c.turn_to(page: :redirect)

      assert_equal [%i[a redirect], %i[redirect b]], turns
      assert_equal([%i[a redirect], %i[redirect b]], h.app.turned_events.map { |e| [e.from, e.to] })
    end
  end
end
