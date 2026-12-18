# frozen_string_literal: true

require_relative "codex_fixtures"

class TestCodexNavigation < Minitest::Test
  include CodexFixtures

  class Counted
    include Thaum::Sigil

    class << self
      attr_accessor :built
    end
    self.built = 0

    def initialize = (self.class.built += 1)
  end

  # Label needs an argument, so declare a no-arg variant for `pages`.
  class FirstLabel < CodexFixtures::Label
    def initialize = super("first")
  end

  class LazyBook
    include Thaum::Codex

    pages first: FirstLabel, counted: Counted
    page(:from_ivar) { CodexFixtures::Label.new(@greeting) }

    def initialize = (@greeting = "hello")
  end

  def test_pages_are_built_on_first_visit_only
    Counted.built = 0
    run_book(LazyBook.new) do |h|
      assert_equal 0, Counted.built
      h.app.codex.turn_to(page: :counted)
      h.app.codex.turn_to(page: :first)
      h.app.codex.turn_to(page: :counted)

      assert_equal 1, Counted.built
    end
  end

  def test_block_pages_read_codex_ivars
    book = LazyBook.new
    book.turn_to(page: :from_ivar)

    assert_equal "hello", book.current_page.label
  end

  def test_first_declared_page_is_current_initially
    run_book do |h|
      assert_equal :one, h.app.codex.current_page_name
      assert_includes h.text, "page:one"
    end
  end

  def test_turn_to_before_mount_sets_the_start_page_without_history_or_events
    book = Book.new
    book.turn_to(page: :two)
    run_book(book) do |h|
      assert_includes h.text, "page:two"
      assert_empty book.history
      assert_nil book.turns
      assert_empty h.app.turned_events
    end
  end

  def test_turn_to_shows_the_page_and_returns_its_name
    run_book do |h|
      assert_equal :three, h.app.codex.turn_to(page: :three)
      h.tick

      assert_includes h.text, "page:three"
      refute_includes h.text, "page:one"
    end
  end

  def test_turn_to_current_page_is_a_no_op
    run_book do |h|
      assert_nil h.app.codex.turn_to(page: :one)
      assert_empty h.app.codex.history
      assert_empty h.app.turned_events
    end
  end

  def test_turn_to_unknown_page_raises_listing_declared_names
    run_book do |h|
      error = assert_raises(Thaum::MissingPageError) { h.app.codex.turn_to(page: :nope) }
      assert_includes error.message, "CodexFixtures::Book"
      assert_includes error.message, ":nope"
      assert_includes error.message, "[:one, :two, :three]"
    end
  end

  def test_order_verbs_move_through_declaration_order
    run_book do |h|
      c = h.app.codex

      assert_equal :two, c.turn_next
      assert_equal :three, c.turn_next
      assert_equal :two, c.turn_prev
      assert_equal :three, c.turn_last
      assert_equal :one, c.turn_first
    end
  end

  def test_ends_stop_by_default
    run_book do |h|
      c = h.app.codex

      assert_nil c.turn_prev
      assert_nil c.turn_first
      c.turn_last

      assert_nil c.turn_next
      assert_nil c.turn_last
      assert_equal :three, c.current_page_name
    end
  end

  def test_wraps_around_wraps_both_ends
    run_book(WrappingBook.new) do |h|
      c = h.app.codex

      assert_equal :three, c.turn_prev
      assert_equal :one, c.turn_next
    end
  end

  def test_first_and_last_page_predicates
    run_book do |h|
      c = h.app.codex

      assert_predicate c, :first_page?
      refute_predicate c, :last_page?
      c.turn_last

      assert_predicate c, :last_page?
      refute_predicate c, :first_page?
    end
  end

  def test_predicates_are_false_when_wrapping
    run_book(WrappingBook.new) do |h|
      refute_predicate h.app.codex, :first_page?
      refute_predicate h.app.codex, :last_page?
    end
  end

  class SinglePage
    include Thaum::Codex

    wraps_around
    page(:only) { CodexFixtures::Label.new("only") }
  end

  def test_single_wrapping_page_does_not_turn
    run_book(SinglePage.new) do |h|
      assert_nil h.app.codex.turn_next
      assert_nil h.app.codex.turn_prev
      assert_empty h.app.turned_events
    end
  end

  class Empty
    include Thaum::Codex
  end

  def test_empty_codex_has_no_page
    run_book(Empty.new) do |h|
      c = h.app.codex

      assert_nil c.current_page
      assert_nil c.current_page_name
      assert_nil c.turn_next
      assert_nil c.turn_last
      assert_nil c.back
    end
  end

  class Chromed
    include Thaum::Codex

    page(:one) { CodexFixtures::Label.new("one") }
    page(:two) { CodexFixtures::Label.new("two") }

    attr_reader :title

    def initialize = (@title = CodexFixtures::Label.new("title"))

    def partition
      vertical do
        region(height: 1)     { @title }
        region(height: :fill) { current_page }
      end
    end
  end

  def test_chrome_stays_mounted_while_pages_swap
    run_book(Chromed.new) do |h|
      c = h.app.codex
      c.turn_next
      c.turn_prev
      h.tick

      assert_equal 1, c.title.mounts
      assert_equal 0, c.title.unmounts
      assert_includes h.text, "page:title"
      assert_includes h.text, "page:one"
    end
  end

  # A page whose factory or partition raises.
  class Broken
    include Thaum::Octagram

    def partition = raise("broken partition")
  end

  class Fragile
    include Thaum::Codex

    page(:one)     { CodexFixtures::Label.new("one") }
    page(:raises)  { raise "factory failed" }
    page(:broken)  { Broken.new }
    page(:two)     { CodexFixtures::Label.new("two") }
  end

  def test_a_turn_whose_page_fails_to_build_is_rolled_back
    run_book(Fragile.new) do |h|
      c = h.app.codex
      _out, err = capture_io { assert_nil c.turn_to(page: :raises) }

      assert_match(/factory failed/, err)
      assert_equal :one, c.current_page_name
      assert_empty c.history
      assert_empty h.app.turned_events
      h.tick

      assert_includes h.text, "page:one"
      assert_equal :two, c.turn_to(page: :two)
    end
  end

  def test_a_turn_whose_page_partition_raises_is_rolled_back_with_its_trip
    run_book(Fragile.new) do |h|
      c = h.app.codex
      cancelled = false
      capture_io { assert_nil c.consult(page: :broken, on_cancel: -> { cancelled = true }) { nil } }

      assert_equal :one, c.current_page_name
      refute_predicate c, :consulting?
      refute cancelled
      assert_empty h.app.turned_events
      capture_io { assert_nil c.turn_to(page: :broken) }

      assert_equal :one, c.current_page_name
    end
  end

  class StartsOnTwo < CodexFixtures::BookApp
    def on_mount = codex.turn_to(page: :two)
  end

  def test_turn_to_from_app_on_mount_shows_that_page
    Thaum::Test::Harness.run(StartsOnTwo.new(CodexFixtures::Book.new), cols: 30, rows: 6) do |h|
      c = h.app.codex

      assert_equal :two, c.current_page_name
      assert_includes h.text, "page:two"
      refute_includes h.text, "page:one"
      assert_equal 1, c.current_page.mounts
      assert_empty c.history
      assert_empty h.app.turned_events
    end
  end
end
