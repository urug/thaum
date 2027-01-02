# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# The Sigil that gets a :press keeps the :drag and :release events that
# follow it, wherever the pointer goes, until the release.
class TestPointerCapture < Minitest::Test
  class Probe
    include Thaum::Sigil

    attr_reader :log

    def initialize(name, log)
      @name = name
      @log  = log
    end

    def on_mouse(event) = (@log << [@name, event.action, event.x, event.y])
    def on_mouse_leave = (@log << [@name, :leave])
  end

  # Two 10x5 Sigils side by side, A at x 0..9 and B at x 10..19, on a
  # 30-column screen, so x 20..29 hits nothing.
  class PairApp
    include Thaum::App

    attr_reader :a, :b, :log
    attr_accessor :show_b

    def initialize
      @log    = []
      @a      = Probe.new(:a, @log)
      @b      = Probe.new(:b, @log)
      @show_b = true
    end

    def on_mouse(event) = (@log << [:app, event.action, event.x, event.y])

    def partition
      horizontal do
        region(width: 10) { @a }
        region(width: 10) { @b } if @show_b
      end
    end
  end

  # A Probe whose on_mouse_leave runs a block, for handlers that summon or
  # end overlays while a capture is being cancelled.
  class LeaveHook < Probe
    attr_accessor :on_leave

    def on_mouse_leave
      super
      on_leave&.call
    end
  end

  # Records on_blur and on_unmount too, to catch a teardown that runs twice.
  class LifecycleProbe < LeaveHook
    def on_blur = (@log << [@name, :blur])
    def on_unmount = (@log << [@name, :unmount])
  end

  def run_app(app = PairApp.new, &)
    Thaum::Test::Harness.run(app, cols: 30, rows: 5) { |h| yield h, app }
  end

  def test_drag_and_release_stay_with_the_pressed_sigil
    run_app do |h, app|
      h.mouse(action: :press, button: :left, x: 2, y: 1)
      h.mouse(action: :drag, button: :left, x: 12, y: 3)
      h.mouse(action: :release, button: :left, x: 13, y: 3)

      assert_equal [[:a, :press, 2, 1], %i[a leave], [:a, :drag, 12, 3], [:a, :release, 13, 3]], app.log
    end
  end

  def test_captured_coordinates_can_be_negative_or_past_the_edges
    run_app do |h, app|
      h.mouse(action: :press, button: :left, x: 12, y: 1)
      h.mouse(action: :drag, button: :left, x: 3, y: 4)
      h.mouse(action: :drag, button: :left, x: 25, y: 0)

      assert_includes app.log, [:b, :drag, -7, 4]
      assert_includes app.log, [:b, :drag, 15, 0]
    end
  end

  def test_release_ends_the_capture
    run_app do |h, app|
      h.mouse(action: :press, button: :left, x: 2, y: 1)
      h.mouse(action: :release, button: :left, x: 2, y: 1)
      app.log.clear
      h.mouse(action: :drag, button: :right, x: 12, y: 1)

      assert_equal [%i[a leave], [:b, :drag, 2, 1]], app.log
      refute_predicate app.a, :mouse_captured?
    end
  end

  def test_mouse_captured_is_true_between_press_and_release
    run_app do |h, app|
      refute_predicate app.a, :mouse_captured?
      h.mouse(action: :press, button: :left, x: 2, y: 1)

      assert_predicate app.a, :mouse_captured?
      refute_predicate app.b, :mouse_captured?
    end
  end

  def test_leave_fires_once_on_exit_and_again_after_reentry
    run_app do |h, app|
      h.mouse(action: :press, button: :left, x: 2, y: 1)
      h.mouse(action: :drag, button: :left, x: 12, y: 1)
      h.mouse(action: :drag, button: :left, x: 14, y: 1)
      h.mouse(action: :drag, button: :left, x: 3, y: 1)
      h.mouse(action: :drag, button: :left, x: 15, y: 1)

      assert_equal 2, app.log.count(%i[a leave])
      assert_empty(app.log.reject { |entry| entry.first == :a })
    end
  end

  def test_release_outside_leaves_the_next_move_to_enter_normally
    run_app do |h, app|
      h.mouse(action: :press, button: :left, x: 2, y: 1)
      h.mouse(action: :release, button: :left, x: 12, y: 1)
      h.mouse(action: :move, x: 13, y: 1)

      assert_equal [:b, :move, 3, 1], app.log.last
      assert_equal 1, app.log.count(%i[a leave])
    end
  end

  def test_press_on_nothing_captures_the_app
    run_app do |h, app|
      h.mouse(action: :press, button: :left, x: 25, y: 1)
      h.mouse(action: :drag, button: :left, x: 2, y: 1)
      h.mouse(action: :release, button: :left, x: 12, y: 2)

      assert_equal [[:app, :press, 25, 1], [:app, :drag, 2, 1], [:app, :release, 12, 2]], app.log
    end
  end

  def test_scroll_while_captured_goes_to_the_sigil_under_the_pointer
    run_app do |h, app|
      h.mouse(action: :press, button: :left, x: 2, y: 1)
      h.mouse(action: :scroll, button: :wheel_down, x: 12, y: 1)
      h.mouse(action: :drag, button: :left, x: 3, y: 1)

      assert_equal [[:a, :press, 2, 1], [:b, :scroll, 2, 1], [:a, :drag, 3, 1]], app.log
      assert_predicate app.a, :mouse_captured?
    end
  end

  # A :move means no button is held (any-motion tracking), and a second
  # :press means the first one's release went missing, e.g. it happened
  # in another window.
  def test_move_while_captured_means_the_release_was_lost
    run_app do |h, app|
      h.mouse(action: :press, button: :left, x: 2, y: 1)
      h.mouse(action: :move, x: 12, y: 1)
      h.mouse(action: :drag, button: :left, x: 13, y: 1)

      assert_equal [[:a, :press, 2, 1], %i[a leave], [:b, :move, 2, 1], [:b, :drag, 3, 1]], app.log
      refute_predicate app.a, :mouse_captured?
    end
  end

  def test_press_while_captured_means_the_release_was_lost
    run_app do |h, app|
      h.mouse(action: :press, button: :left, x: 2, y: 1)
      h.mouse(action: :press, button: :left, x: 12, y: 1)

      assert_equal [[:a, :press, 2, 1], %i[a leave], [:b, :press, 2, 1]], app.log
      assert_predicate app.b, :mouse_captured?
    end
  end

  def test_lost_release_sends_no_second_leave
    run_app do |h, app|
      h.mouse(action: :press, button: :left, x: 2, y: 1)
      h.mouse(action: :drag, button: :left, x: 12, y: 1)
      h.mouse(action: :move, x: 13, y: 1)

      assert_equal 1, app.log.count(%i[a leave])
    end
  end

  def test_captor_repartitioned_away_swallows_the_rest_of_the_drag
    run_app do |h, app|
      h.mouse(action: :press, button: :left, x: 12, y: 1)
      app.show_b = false
      app.repartition
      app.log.clear
      h.mouse(action: :drag, button: :left, x: 2, y: 1)
      h.mouse(action: :release, button: :left, x: 2, y: 1)

      assert_empty app.log
      refute_predicate app.b, :mouse_captured?
      h.mouse(action: :move, x: 3, y: 1)

      assert_equal [[:a, :move, 3, 1]], app.log
    end
  end

  # Unmount reset the Sigil's pointer state, so a drag that resumes after
  # it comes back would belong to a press it no longer knows about.
  def test_captor_removed_and_readded_mid_drag_does_not_get_the_drag_back
    run_app do |h, app|
      h.mouse(action: :press, button: :left, x: 12, y: 1)
      app.show_b = false
      app.repartition
      app.show_b = true
      app.repartition
      app.log.clear
      h.mouse(action: :drag, button: :left, x: 13, y: 1)

      assert_empty app.log
      refute_predicate app.b, :mouse_captured?
    end
  end

  def placed(sigil, **) = TestSupport::PlacedOverlay.new(sigil, **)

  def test_summon_mid_drag_cancels_and_swallows_the_rest
    run_app do |h, app|
      h.mouse(action: :press, button: :left, x: 2, y: 1)
      app.summon(placed(Probe.new(:top, app.log), width: 10, height: 3))

      assert_equal %i[a leave], app.log.last
      refute_predicate app.a, :mouse_captured?
      app.log.clear
      h.mouse(action: :drag, button: :left, x: 3, y: 1)
      h.mouse(action: :release, button: :left, x: 3, y: 1)

      assert_empty app.log
    end
  end

  def test_a_sigil_in_an_overlay_captures_and_sees_coordinates_outside_its_rect
    run_app do |h, app|
      app.summon(placed(Probe.new(:top, app.log), width: 10, height: 3, x: 10, y: 1))
      h.mouse(action: :press, button: :left, x: 12, y: 2)
      h.mouse(action: :drag, button: :left, x: 5, y: 4)
      h.mouse(action: :release, button: :left, x: 5, y: 4)

      assert_equal [[:top, :press, 2, 1], %i[top leave], [:top, :drag, -5, 3], [:top, :release, -5, 3]],
                   app.log
    end
  end

  def test_ending_the_overlay_mid_drag_swallows_the_rest
    run_app do |h, app|
      overlay = placed(Probe.new(:top, app.log), width: 10, height: 3, x: 10, y: 1)
      app.summon(overlay)
      h.mouse(action: :press, button: :left, x: 12, y: 2)
      overlay.dismiss
      app.log.clear
      h.mouse(action: :drag, button: :left, x: 2, y: 1)
      h.mouse(action: :release, button: :left, x: 2, y: 1)

      assert_empty app.log
    end
  end

  # Passes presses through its top 4 rows; its Sigil sits on the last row.
  class PassTip
    include Thaum::Overlay

    def initialize(sigil) = (@sigil = sigil)

    def partition
      sigil = @sigil
      vertical do
        backdrop(height: 4, press: :pass)
        region(height: 1) { sigil }
      end
    end
  end

  # Only an overlay opening, or the captor leaving the tree, cancels a
  # capture: one that holds nothing of the gesture can end under it.
  def test_a_capture_survives_an_unrelated_overlay_ending
    run_app do |h, app|
      tip = PassTip.new(Probe.new(:tip, app.log))
      app.summon(tip)
      h.mouse(action: :press, button: :left, x: 2, y: 1)

      assert_predicate app.a, :mouse_captured?
      tip.dismiss
      app.log.clear
      h.mouse(action: :drag, button: :left, x: 3, y: 1)
      h.mouse(action: :release, button: :left, x: 3, y: 1)

      assert_equal [[:a, :drag, 3, 1], [:a, :release, 3, 1]], app.log
    end
  end

  def test_a_press_beside_an_overlays_sigil_does_not_drag_into_it
    run_app do |h, app|
      app.summon(placed(Probe.new(:top, app.log), width: 10, height: 3, x: 10, y: 1))
      h.mouse(action: :press, button: :left, x: 2, y: 0)
      h.mouse(action: :drag, button: :left, x: 12, y: 2)
      h.mouse(action: :release, button: :left, x: 12, y: 2)

      assert_empty app.log
    end
  end

  # Ending an overlay unmounts its captor, which is forgotten rather than
  # told it lost the pointer, so a leave handler cannot end it again.
  def test_ending_the_overlay_mid_drag_runs_its_teardown_once
    run_app do |h, app|
      top = LifecycleProbe.new(:top, app.log)
      overlay = placed(top, width: 10, height: 3, x: 10, y: 1)
      top.on_leave = -> { overlay.dismiss }
      app.summon(overlay)
      h.mouse(action: :press, button: :left, x: 12, y: 2)
      app.log.clear
      overlay.dismiss

      assert_equal 1, app.log.count(%i[top blur])
      assert_equal 1, app.log.count(%i[top unmount])
      assert_empty app.thaum_overlays
    end
  end

  def test_a_leave_handler_that_summons_while_an_overlay_ends_does_not_orphan_it
    run_app do |h, app|
      top = LeaveHook.new(:top, app.log)
      other = Probe.new(:other, app.log)
      second = placed(other, width: 4)
      top.on_leave = -> { app.summon(second) }
      overlay = placed(top, width: 10, height: 3, x: 10, y: 1)
      app.summon(overlay)
      h.mouse(action: :press, button: :left, x: 12, y: 2)
      overlay.dismiss

      assert_equal(other.thaum_mounted == true, app.thaum_overlays.include?(second),
                   "an overlay is mounted exactly when the App has it open")
    end
  end

  # A leave handler run by the press itself can summon an overlay. The
  # pointer then belongs to the overlay, so the press and the drag that
  # follows go to nobody.
  def test_press_whose_leave_handler_summons_an_overlay_goes_to_nobody
    app = PairApp.new
    hook = LeaveHook.new(:a, app.log)
    app.instance_variable_set(:@a, hook)
    run_app(app) do |h, _|
      h.mouse(action: :move, x: 2, y: 1)
      hook.on_leave = -> { app.summon(placed(Probe.new(:top, app.log), width: 4, x: 25, y: 4)) }
      app.log.clear
      h.mouse(action: :press, button: :left, x: 12, y: 1)
      h.mouse(action: :drag, button: :left, x: 13, y: 1)
      h.mouse(action: :release, button: :left, x: 13, y: 1)

      assert_equal [%i[a leave]], app.log
      refute_predicate app.b, :mouse_captured?
    end
  end

  def test_lost_release_whose_leave_handler_summons_an_overlay_routes_to_the_overlay
    app = PairApp.new
    hook = LeaveHook.new(:a, app.log)
    app.instance_variable_set(:@a, hook)
    run_app(app) do |h, _|
      h.mouse(action: :press, button: :left, x: 2, y: 1)
      hook.on_leave = -> { app.summon(placed(Probe.new(:top, app.log), width: 10, height: 3, x: 10, y: 0)) }
      app.log.clear
      h.mouse(action: :press, button: :left, x: 12, y: 1)

      assert_equal [%i[a leave], [:top, :press, 2, 1]], app.log
    end
  end

  # Copilot on #73, for the modal: a captor whose leave handler removes it
  # has no rect by the time the drag would be delivered.
  def test_captor_whose_leave_handler_ends_its_overlay_gets_no_drag
    run_app do |h, app|
      top = LeaveHook.new(:top, app.log)
      overlay = placed(top, width: 10, height: 3, x: 10, y: 1)
      top.on_leave = -> { overlay.dismiss }
      app.summon(overlay)
      h.mouse(action: :press, button: :left, x: 12, y: 2)
      h.mouse(action: :drag, button: :left, x: 2, y: 2)
      h.mouse(action: :release, button: :left, x: 2, y: 2)

      assert_equal [[:top, :press, 2, 1], %i[top leave]], app.log
    end
  end

  def test_captured_release_whose_leave_summons_an_overlay_is_not_delivered
    run_app do |h, app|
      hook = LeaveHook.new(:a, app.log)
      app.instance_variable_set(:@a, hook)
      app.repartition
      h.mouse(action: :press, button: :left, x: 2, y: 1)
      hook.on_leave = -> { app.summon(placed(Probe.new(:top, app.log), width: 4, x: 25, y: 4)) }
      h.mouse(action: :release, button: :left, x: 12, y: 1)

      assert_equal [[:a, :press, 2, 1], %i[a leave]], app.log
    end
  end

  # Copilot on #73, for the modal: pressing inside an overlay can run the
  # leave handler of a Sigil hovered before it opened, and that handler can
  # end the overlay.
  def test_press_into_an_overlay_ended_by_a_leave_handler_is_swallowed
    run_app do |h, app|
      hook = LeaveHook.new(:a, app.log)
      app.instance_variable_set(:@a, hook)
      app.repartition
      h.mouse(action: :move, x: 2, y: 1)
      overlay = placed(Probe.new(:top, app.log), width: 10, height: 3, x: 10, y: 1)
      app.summon(overlay)
      hook.on_leave = -> { overlay.dismiss }
      h.mouse(action: :press, button: :left, x: 12, y: 2)
      h.mouse(action: :drag, button: :left, x: 13, y: 2)

      assert_equal [[:a, :move, 2, 1], %i[a leave]], app.log
    end
  end

  def test_press_on_a_sigil_a_leave_handler_removed_is_dropped
    run_app do |h, app|
      hook = LeaveHook.new(:a, app.log)
      app.instance_variable_set(:@a, hook)
      app.repartition
      h.mouse(action: :move, x: 2, y: 1)
      hook.on_leave = lambda {
        app.show_b = false
        app.repartition
      }
      h.mouse(action: :press, button: :left, x: 12, y: 1)
      h.mouse(action: :drag, button: :left, x: 13, y: 1)

      assert_equal [[:a, :move, 2, 1], %i[a leave]], app.log
    end
  end
end
