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

  # A Probe whose on_mouse_leave runs a block, for handlers that open or
  # close modals while a capture is being cancelled.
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

  def test_show_modal_mid_drag_cancels_and_swallows_the_rest
    run_app do |h, app|
      modal = Probe.new(:modal, app.log)
      h.mouse(action: :press, button: :left, x: 2, y: 1)
      app.show_modal(sigil: modal, width: 10, height: 3, x: 0, y: 0)

      assert_equal %i[a leave], app.log.last
      refute_predicate app.a, :mouse_captured?
      app.log.clear
      h.mouse(action: :drag, button: :left, x: 3, y: 1)
      h.mouse(action: :release, button: :left, x: 3, y: 1)

      assert_empty app.log
    end
  end

  def test_modal_captures_and_sees_coordinates_outside_its_rect
    run_app do |h, app|
      modal = Probe.new(:modal, app.log)
      app.show_modal(sigil: modal, width: 10, height: 3, x: 10, y: 1)
      h.mouse(action: :press, button: :left, x: 12, y: 2)
      h.mouse(action: :drag, button: :left, x: 5, y: 4)
      h.mouse(action: :release, button: :left, x: 5, y: 4)

      assert_equal [[:modal, :press, 2, 1], %i[modal leave], [:modal, :drag, -5, 3], [:modal, :release, -5, 3]],
                   app.log
    end
  end

  def test_hide_modal_mid_drag_swallows_the_rest
    run_app do |h, app|
      modal = Probe.new(:modal, app.log)
      app.show_modal(sigil: modal, width: 10, height: 3, x: 10, y: 1)
      h.mouse(action: :press, button: :left, x: 12, y: 2)
      app.hide_modal
      app.log.clear
      h.mouse(action: :drag, button: :left, x: 2, y: 1)
      h.mouse(action: :release, button: :left, x: 2, y: 1)

      assert_empty app.log
    end
  end

  def test_press_outside_a_modal_swallows_its_drag_into_the_modal
    run_app do |h, app|
      modal = Probe.new(:modal, app.log)
      app.show_modal(sigil: modal, width: 10, height: 3, x: 10, y: 1)
      h.mouse(action: :press, button: :left, x: 2, y: 0)
      h.mouse(action: :drag, button: :left, x: 12, y: 2)
      h.mouse(action: :release, button: :left, x: 12, y: 2)

      assert_empty app.log
    end
  end

  # hide_modal clears its state before any callback; cancelling the
  # capture must not run a leave handler ahead of that.
  def test_hide_modal_mid_drag_runs_the_modal_teardown_once
    run_app do |h, app|
      modal = LifecycleProbe.new(:modal, app.log)
      modal.on_leave = -> { app.hide_modal }
      app.show_modal(sigil: modal, width: 10, height: 3, x: 10, y: 1)
      h.mouse(action: :press, button: :left, x: 12, y: 2)
      app.log.clear
      app.hide_modal

      assert_equal 1, app.log.count(%i[modal blur])
      assert_equal 1, app.log.count(%i[modal unmount])
      assert_nil app.thaum_modal_sigil
    end
  end

  def test_leave_handler_that_shows_a_modal_during_hide_does_not_orphan_it
    run_app do |h, app|
      modal = LeaveHook.new(:modal, app.log)
      other = Probe.new(:other, app.log)
      modal.on_leave = -> { app.show_modal(sigil: other, width: 4, height: 1, x: 0, y: 0) }
      app.show_modal(sigil: modal, width: 10, height: 3, x: 10, y: 1)
      h.mouse(action: :press, button: :left, x: 12, y: 2)
      app.hide_modal

      assert(app.thaum_modal_sigil.nil? || other.thaum_mounted)
      refute(other.thaum_mounted && !app.thaum_modal_sigil.equal?(other), "a mounted modal the App doesn't know about")
    end
  end

  # A leave handler run by the press itself can open a modal. The press
  # still reaches the Sigil it hit, but the drag that follows belongs to
  # nobody: the Sigil is under a modal now.
  def test_press_whose_leave_handler_opens_a_modal_is_not_captured
    app = PairApp.new
    hook = LeaveHook.new(:a, app.log)
    app.instance_variable_set(:@a, hook)
    run_app(app) do |h, _|
      h.mouse(action: :move, x: 2, y: 1)
      hook.on_leave = -> { app.show_modal(sigil: Probe.new(:modal, app.log), width: 4, height: 1, x: 25, y: 4) }
      h.mouse(action: :press, button: :left, x: 12, y: 1)
      app.log.clear
      h.mouse(action: :drag, button: :left, x: 13, y: 1)
      h.mouse(action: :release, button: :left, x: 13, y: 1)

      assert_empty app.log
      refute_predicate app.b, :mouse_captured?
    end
  end

  def test_lost_release_whose_leave_handler_opens_a_modal_routes_to_the_modal
    app = PairApp.new
    hook = LeaveHook.new(:a, app.log)
    app.instance_variable_set(:@a, hook)
    run_app(app) do |h, _|
      h.mouse(action: :press, button: :left, x: 2, y: 1)
      hook.on_leave = -> { app.show_modal(sigil: Probe.new(:modal, app.log), width: 10, height: 3, x: 10, y: 0) }
      app.log.clear
      h.mouse(action: :press, button: :left, x: 12, y: 1)

      assert_equal [%i[a leave], [:modal, :press, 2, 1]], app.log
    end
  end

  # Copilot on #73: a captured modal that hides itself on leave has no rect
  # by the time the drag would be delivered.
  def test_captured_modal_that_hides_itself_on_leave_gets_no_drag
    run_app do |h, app|
      modal = LeaveHook.new(:modal, app.log)
      modal.on_leave = -> { app.hide_modal }
      app.show_modal(sigil: modal, width: 10, height: 3, x: 10, y: 1)
      h.mouse(action: :press, button: :left, x: 12, y: 2)
      h.mouse(action: :drag, button: :left, x: 2, y: 2)
      h.mouse(action: :release, button: :left, x: 2, y: 2)

      assert_equal [[:modal, :press, 2, 1], %i[modal leave]], app.log
    end
  end

  def test_captured_release_whose_leave_opens_a_modal_is_not_delivered
    run_app do |h, app|
      hook = LeaveHook.new(:a, app.log)
      app.instance_variable_set(:@a, hook)
      app.repartition
      h.mouse(action: :press, button: :left, x: 2, y: 1)
      hook.on_leave = -> { app.show_modal(sigil: Probe.new(:modal, app.log), width: 4, height: 1, x: 25, y: 4) }
      h.mouse(action: :release, button: :left, x: 12, y: 1)

      assert_equal [[:a, :press, 2, 1], %i[a leave]], app.log
    end
  end

  # Copilot on #73: pressing inside a modal can run the leave handler of a
  # Sigil hovered before it opened, and that handler can hide the modal.
  def test_press_into_a_modal_hidden_by_a_leave_handler_is_swallowed
    run_app do |h, app|
      hook = LeaveHook.new(:a, app.log)
      app.instance_variable_set(:@a, hook)
      app.repartition
      h.mouse(action: :move, x: 2, y: 1)
      app.show_modal(sigil: Probe.new(:modal, app.log), width: 10, height: 3, x: 10, y: 1)
      hook.on_leave = -> { app.hide_modal }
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
