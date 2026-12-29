# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# A Timer is scheduled only on the main thread: the thread that started the
# App's loop. On an App that has started, or a node attached to one,
# after / every from any other thread (an Action's pool thread) schedule
# nothing, warn, and return a cancelled Timer, since a tick on the main
# thread advances and cancels the same timers. An Action under the Harness
# runs inline on the main thread, so it schedules as a handler does.
class TestOffThreadScheduling < Minitest::Test
  class Plain
    include Thaum::Sigil

    def render(canvas:, theme:) = canvas.text(content: "*", fg: theme.fg)
  end

  class HostApp
    include Thaum::App

    attr_reader :plain

    def initialize = (@plain = Plain.new)
    def partition = vertical { region(height: 1) { @plain } }
  end

  def test_after_from_another_thread_warns_and_returns_a_cancelled_timer
    Thaum::Test::Harness.run(HostApp.new) do |h|
      fired = false
      timer = nil
      err = capture_io { Thread.new { timer = h.app.plain.after(0.1) { fired = true } }.join }.last
      h.tick(delta: 0.5)

      assert_predicate timer, :cancelled?
      assert_equal 0, h.app.plain.scheduler.count
      refute fired
      assert_match(/#{Regexp.escape(Plain.name)}#after scheduled nothing: called off the main thread/, err)
    end
  end

  def test_every_from_another_thread_warns_and_returns_a_cancelled_timer
    Thaum::Test::Harness.run(HostApp.new) do |h|
      timer = nil
      err = capture_io { Thread.new { timer = h.app.plain.every(0.1) { nil } }.join }.last

      assert_predicate timer, :cancelled?
      assert_equal 0, h.app.plain.scheduler.count
      assert_match(/#{Regexp.escape(Plain.name)}#every scheduled nothing: called off the main thread/, err)
    end
  end

  def test_the_apps_after_from_another_thread_is_refused
    Thaum::Test::Harness.run(HostApp.new) do |h|
      timer = nil
      err = capture_io { Thread.new { timer = h.app.after(0.1) { nil } }.join }.last

      assert_predicate timer, :cancelled?
      assert_match(/#{Regexp.escape(HostApp.name)}#after scheduled nothing: called off the main thread/, err)
    end
  end

  # A Sigil an Action built and has not handed over yet has no App, and
  # nothing ticks its timers until the main thread mounts it, so there is
  # nothing to race.
  def test_a_node_with_no_app_schedules_from_any_thread
    Thaum::Test::Harness.run(HostApp.new) do |_h|
      plain = Plain.new
      timer = nil
      err = capture_io { Thread.new { timer = plain.after(0.1) { nil } }.join }.last

      refute_predicate timer, :cancelled?
      assert_equal 1, plain.scheduler.count
      assert_empty err
    end
  end

  def test_another_thread_still_raises_for_a_missing_block_or_a_bad_interval
    Thaum::Test::Harness.run(HostApp.new) do |h|
      plain = h.app.plain
      capture_io do
        Thread.new do
          assert_raises(ArgumentError) { plain.after(0.1) }
          assert_raises(ArgumentError) { plain.every(0) { nil } }
        end.join
      end
    end
  end

  class Later
    include Thaum::Action

    def schedule(node, fired) = node.after(0.1) { fired << true }
  end

  class ActingApp < HostApp
    key_mapping "a" => :act

    attr_reader :fired

    def act
      @fired = []
      Later.schedule(@plain, @fired)
    end
  end

  def test_an_action_under_the_harness_runs_on_the_main_thread_and_schedules
    Thaum::Test::Harness.run(ActingApp.new) do |h|
      err = capture_io do
        h.key("a")
        h.tick(delta: 0.1)
      end.last

      assert_equal [true], h.app.fired
      assert_empty err
    end
  end

  # Before its loop starts an App has no main thread, and nothing ticks.
  def test_an_app_whose_loop_has_not_started_schedules_from_any_thread
    app = HostApp.new
    timer = Thread.new { app.after(0.1) { nil } }.value

    refute_predicate timer, :cancelled?
    assert_equal 1, app.scheduler.count
  end

  # The node's Scheduler is public; scheduling through it is checked the same.
  def test_the_nodes_scheduler_from_another_thread_is_refused
    Thaum::Test::Harness.run(HostApp.new) do |h|
      timer = nil
      err = capture_io { Thread.new { timer = h.app.plain.scheduler.every(0.1) { nil } }.join }.last

      assert_predicate timer, :cancelled?
      assert_equal 0, h.app.plain.scheduler.count
      assert_match(/#{Regexp.escape(Plain.name)}#every scheduled nothing: called off the main thread/, err)
    end
  end
end
