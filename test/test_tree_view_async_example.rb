# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "../examples/tree_view_async"

# Drives the shipped example, and its real RemoteLister Action, through the
# harness so it can't rot.
class TestTreeViewAsyncExample < Minitest::Test
  # Holds posted Action work until run_all, so a test can look at the tree
  # while a load is still in flight. The Harness's own pool runs it inline.
  # Mimics only `post { }`, the one call Thaum::Action makes on its pool.
  class DeferredPool
    def initialize = @jobs = []
    def post(&job) = @jobs << job
    def size = @jobs.size

    def run_all
      @jobs.shift.call until @jobs.empty?
    end
  end

  def run_app(deferred: false)
    Thaum::Test::Harness.run(AsyncTreeViewApp.new(latency: 0), cols: 40, rows: 10) do |h|
      pool = DeferredPool.new
      Thaum::Action.pool = pool if deferred
      yield h, pool
    end
  end

  def test_opening_a_folder_lists_it_through_the_action
    run_app do |h|
      h.key(:right)

      assert_includes h.text, "├─▸ thaum"
      assert_includes h.text, "└── notes.txt"
      refute_includes h.text, "loading"
    end
  end

  def test_the_placeholder_shows_until_the_result_arrives
    run_app(deferred: true) do |h, pool|
      h.key(:right)

      assert_includes h.text, "▾ projects"
      assert_includes h.text, "└── … loading"
      assert h.app.tree.loading?(h.app.tree.current)

      pool.run_all
      h.tick # the result event is on the queue; drain it on the main loop

      refute_includes h.text, "loading"
      assert_includes h.text, "└── notes.txt"
    end
  end

  def test_opening_again_while_loading_does_not_list_twice
    run_app(deferred: true) do |h, pool|
      h.key(:right).key(:left).key(:right)
      assert_equal 1, pool.size

      pool.run_all
      h.tick
      assert_includes h.text, "└── notes.txt"
    end
  end

  def test_a_result_after_closing_keeps_the_folder_closed
    run_app(deferred: true) do |h, pool|
      h.key(:right).key(:left)
      pool.run_all
      h.tick

      assert_includes h.text, "▸ projects"
      refute_includes h.text, "notes.txt"
      h.key(:right)
      assert_includes h.text, "└── notes.txt"
      assert_equal 0, pool.size, "loaded children are not fetched again"
    end
  end

  def test_a_failed_listing_closes_the_folder_and_retries_on_the_next_open
    run_app(deferred: true) do |h, pool|
      h.key(:down).key(:down).key(:right)
      pool.run_all
      h.tick

      assert_includes h.text, "▸ offline"
      refute_includes h.text, "loading"
      assert_includes h.text, "offline is unreachable"

      h.key(:right)
      assert_equal 1, pool.size, "the next open lists it again"
      assert_includes h.text, "└── … loading"
    end
  end

  def test_picking_a_file_in_a_loaded_folder
    run_app do |h|
      h.key(:right).key(:down).key(:down).key(:enter)

      assert_includes h.text, "picked projects/notes.txt"
    end
  end
end
