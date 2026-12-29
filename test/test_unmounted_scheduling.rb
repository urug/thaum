# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# A timer runs only while its node is mounted. A node that has unmounted
# and not mounted again (from its own on_unmount included) schedules
# nothing: after / every warn and return a cancelled Timer. A node that
# has never mounted may schedule, and those timers start when it mounts.
class TestUnmountedScheduling < Minitest::Test
  class Plain
    include Thaum::Sigil

    def render(canvas:, theme:) = canvas.text(content: "*", fg: theme.fg)
  end

  class Toggling
    include Thaum::App

    attr_reader :plain

    def initialize(plain = Plain.new)
      @plain = plain
      @shown = true
    end

    def partition
      vertical do
        region(height: 1) { Thaum::Text.new(content: "top") }
        region(height: 1) { @plain } if @shown
      end
    end

    def toggle!
      @shown = !@shown
      repartition
    end
  end

  def test_a_sigil_repartitioned_away_schedules_nothing
    Thaum::Test::Harness.run(Toggling.new) do |h|
      plain = h.app.plain
      h.app.toggle!
      fired = false
      timer = nil
      err = capture_io { timer = plain.after(0.5) { fired = true } }.last
      h.app.toggle!
      h.tick(delta: 1.0)

      refute fired, "a timer scheduled while unmounted ran after the remount"
      assert_predicate timer, :cancelled?
      assert_match(/#{Regexp.escape(Plain.name)}#after scheduled nothing/, err)
    end
  end

  def test_every_on_an_unmounted_sigil_warns_and_returns_a_cancelled_timer
    Thaum::Test::Harness.run(Toggling.new) do |h|
      plain = h.app.plain
      h.app.toggle!
      timer = nil
      err = capture_io { timer = plain.every(0.5) { nil } }.last

      assert_predicate timer, :cancelled?
      assert_equal 0, plain.scheduler.count
      assert_match(/#{Regexp.escape(Plain.name)}#every scheduled nothing/, err)
    end
  end

  def test_the_scheduler_of_an_unmounted_sigil_schedules_nothing
    Thaum::Test::Harness.run(Toggling.new) do |h|
      plain = h.app.plain
      h.app.toggle!
      timer = nil
      err = capture_io { timer = plain.scheduler.after(0.5) { nil } }.last

      assert_predicate timer, :cancelled?
      assert_equal 0, plain.scheduler.count
      assert_match(/#{Regexp.escape(Plain.name)}#after scheduled nothing/, err)
    end
  end

  def test_an_unmounted_node_still_raises_for_a_missing_block_or_a_bad_interval
    Thaum::Test::Harness.run(Toggling.new) do |h|
      plain = h.app.plain
      h.app.toggle!

      assert_raises(ArgumentError) { plain.after(0.5) }
      assert_raises(ArgumentError) { plain.every(0) { nil } }
    end
  end

  class LateScheduler < Plain
    attr_reader :late

    def on_unmount = (@late = after(0.1) { nil })
  end

  def test_scheduling_from_on_unmount_warns_and_returns_a_cancelled_timer
    Thaum::Test::Harness.run(Toggling.new(LateScheduler.new)) do |h|
      err = capture_io { h.app.toggle! }.last

      assert_predicate h.app.plain.late, :cancelled?
      assert_match(/#{Regexp.escape(LateScheduler.name)}#after scheduled nothing/, err)
    end
  end

  # reset_pointer_state runs after the node's timers are cancelled, still
  # attached, as the last step of unmounting.
  class PointerResetScheduler < Plain
    attr_reader :late

    def reset_pointer_state = (@late = after(0.1) { nil })
  end

  def test_scheduling_from_reset_pointer_state_during_unmount_is_refused
    Thaum::Test::Harness.run(Toggling.new(PointerResetScheduler.new)) do |h|
      err = capture_io { h.app.toggle! }.last

      assert_predicate h.app.plain.late, :cancelled?
      assert_equal 0, h.app.plain.scheduler.count
      assert_match(/#{Regexp.escape(PointerResetScheduler.name)}#after scheduled nothing/, err)
    end
  end

  def test_a_never_mounted_sigil_schedules_and_its_timer_runs_once_mounted
    plain = Plain.new
    fired = false
    plain.after(0.5) { fired = true }

    Thaum::Test::Harness.run(Toggling.new(plain)) do |h|
      h.tick(delta: 0.5)

      assert fired
    end
  end

  def test_a_remounted_sigil_schedules_again_after_a_refusal
    Thaum::Test::Harness.run(Toggling.new) do |h|
      h.app.toggle!
      capture_io { h.app.plain.after(0.5) { nil } }
      h.app.toggle!
      fired = false
      h.app.plain.after(0.5) { fired = true }
      h.tick(delta: 0.5)

      assert fired
    end
  end

  # Schedules on its child from its own on_mount. Added Octagrams mount
  # before added Sigils, so on a remount the child is back in the tree but
  # has not mounted yet.
  class ClockFrame
    include Thaum::Octagram

    attr_reader :clock, :ticks

    def initialize
      @clock = Plain.new
      @ticks = 0
    end

    def partition = vertical { region(height: 1) { @clock } }
    def on_mount = @clock.every(1.0) { @ticks += 1 }
  end

  class FrameToggling < Toggling
    def initialize = super(ClockFrame.new)
  end

  def test_a_parent_schedules_on_a_child_that_is_back_in_the_tree_but_not_yet_mounted
    Thaum::Test::Harness.run(FrameToggling.new) do |h|
      frame = h.app.plain
      h.app.toggle!
      err = capture_io { h.app.toggle! }.last
      h.tick(delta: 1.0)

      assert_equal 1, frame.ticks
      assert_empty err
    end
  end

  class BaseApp
    include Thaum::App

    def partition = vertical { region(height: 1) { Thaum::Text.new(content: "base") } }
  end

  def test_an_ended_overlay_schedules_nothing
    Thaum::Test::Harness.run(BaseApp.new) do |h|
      overlay = TestSupport::PlacedOverlay.new(Plain.new, width: 5)
      h.app.summon(overlay)
      overlay.dismiss
      timer = nil
      err = capture_io { timer = overlay.every(0.5) { nil } }.last

      assert_predicate timer, :cancelled?
      assert_equal 0, overlay.scheduler.count
      assert_match(/#{Regexp.escape(TestSupport::PlacedOverlay.name)}#every scheduled nothing/, err)
    end
  end
end
