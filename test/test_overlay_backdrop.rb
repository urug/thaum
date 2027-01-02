# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# backdrop(...) in an overlay's partition reserves see-through space where
# the mouse is eaten: nothing below gets it and neither does the overlay.
# A press on a press: :dismiss backdrop dismisses the overlay; the default,
# press: :block, only eats it. press: :pass lets every mouse event through
# to the layer below, and press: :dismiss_and_pass does too after a press
# has dismissed the overlay. A plain empty region is not backdrop: a press
# there goes to the overlay's on_mouse.
class TestOverlayBackdrop < Minitest::Test
  class Pad
    include Thaum::Sigil

    def initialize(name, log)
      @name = name
      @log = log
    end

    def inspect = "#<Pad #{@name}>"
    def focusable? = true
    def on_mouse(event) = @log << [@name, event.action]
    def on_mouse_leave = @log << [@name, :leave]
    def render(canvas:, theme:); end
  end

  class PadApp
    include Thaum::App

    attr_reader :log, :a

    def initialize
      @log = []
      @a = Pad.new(:a, @log)
    end

    def partition
      a = @a
      vertical { region(height: :fill) { a } }
    end

    def on_mouse(event) = @log << [:app, event.action]
  end

  # Row 0: a press: :dismiss backdrop. Row 1: its Sigil. Row 2: a backdrop
  # with the default press. The rest: a plain empty region.
  class DialogOverlay
    include Thaum::Overlay

    attr_reader :x
    attr_accessor :top_press, :top_height, :broken

    def initialize(log)
      @log = log
      @x = Pad.new(:x, log)
      @top_press = :dismiss
      @top_height = 1
    end

    def partition
      raise "broken partition" if broken

      x = @x
      vertical do
        backdrop(height: top_height, press: top_press)
        region(height: 1) { x }
        backdrop(height: 1)
        region(height: :fill) { nil }
      end
    end

    def on_mouse(event) = @log << [:o, event.action]
  end

  class OptionOverlay
    include Thaum::Overlay

    attr_accessor :options

    def partition
      opts = options
      vertical do
        backdrop(height: 1, **opts)
        region(height: :fill) { nil }
      end
    end
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 6, &)

  def summon_dialog(app)
    overlay = DialogOverlay.new(app.log)
    dismissed = []
    app.summon(overlay) { |on| on.dismiss { dismissed << overlay } }
    app.log.clear
    [overlay, dismissed]
  end

  def press(h, x, y) = h.mouse(action: :press, button: :left, x:, y:)
  def drag(h, x, y) = h.mouse(action: :drag, button: :left, x:, y:)
  def release(h, x, y) = h.mouse(action: :release, button: :left, x:, y:)

  def test_a_press_on_a_dismiss_backdrop_dismisses_the_overlay_and_goes_nowhere
    app = PadApp.new
    harness(app) do |h|
      overlay, dismissed = summon_dialog(app)
      press(h, 2, 0)
      drag(h, 3, 0)
      release(h, 3, 0)

      assert_equal [overlay], dismissed
      assert_empty app.thaum_overlays
      assert_empty app.log
    end
  end

  def test_a_press_on_a_block_backdrop_is_eaten_and_the_overlay_stays
    app = PadApp.new
    harness(app) do |h|
      overlay, dismissed = summon_dialog(app)
      press(h, 2, 2)
      drag(h, 3, 3)
      release(h, 3, 3)

      assert_empty dismissed
      assert_equal [overlay], app.thaum_overlays
      assert_empty app.log
    end
  end

  def test_a_press_on_a_plain_empty_region_still_goes_to_the_overlay
    app = PadApp.new
    harness(app) do |h|
      _, dismissed = summon_dialog(app)
      press(h, 2, 4)

      assert_empty dismissed
      assert_equal [%i[o press]], app.log
    end
  end

  # The terminal reports the press with no move before it, so the leave
  # runs from the press.
  def test_a_press_whose_leave_handler_summons_is_swallowed_rather_than_dismissing
    app = PadApp.new
    harness(app) do |h|
      dialog = DialogOverlay.new(app.log)
      app.summon(dialog)
      child = DialogOverlay.new(app.log)
      dialog.x.define_singleton_method(:on_mouse_leave) { summon(child) }
      h.mouse(action: :move, x: 2, y: 1)
      h.mouse(action: :press, button: :left, x: 2, y: 0)

      assert_equal [dialog, child], app.thaum_overlays
    end
  end

  def test_moves_and_the_wheel_over_a_dismiss_backdrop_are_eaten_and_do_not_dismiss
    app = PadApp.new
    harness(app) do |h|
      overlay, dismissed = summon_dialog(app)
      h.mouse(action: :move, x: 2, y: 0)
      h.mouse(action: :scroll_down, x: 2, y: 0)

      assert_empty dismissed
      assert_equal [overlay], app.thaum_overlays
      assert_empty app.log
    end
  end

  def test_the_pointer_moving_onto_a_backdrop_leaves_the_sigil_it_was_on
    app = PadApp.new
    harness(app) do |h|
      summon_dialog(app)
      h.mouse(action: :move, x: 2, y: 1)
      h.mouse(action: :move, x: 2, y: 2)

      assert_equal [%i[x move], %i[x leave]], app.log
    end
  end

  def test_the_wheel_over_a_backdrop_during_a_held_press_is_eaten
    app = PadApp.new
    harness(app) do |h|
      summon_dialog(app)
      press(h, 2, 1)
      h.mouse(action: :scroll_down, x: 2, y: 2)

      assert_equal [%i[x press]], app.log
    end
  end

  def test_backdrops_follow_a_resize
    app = PadApp.new
    harness(app) do |h|
      overlay, dismissed = summon_dialog(app)
      overlay.top_height = "50%"
      h.resize(10, 8)
      press(h, 2, 3)

      assert_equal [overlay], dismissed
    end
  end

  def test_a_partition_that_raises_keeps_the_previous_backdrops
    app = PadApp.new
    harness(app) do |h|
      overlay, dismissed = summon_dialog(app)
      overlay.broken = true
      _, err = capture_io { overlay.repartition }

      assert_match(/broken partition/, err)
      press(h, 2, 0)

      assert_equal [overlay], dismissed
    end
  end

  def test_press_must_be_one_of_the_four
    app = PadApp.new
    harness(app) do
      overlay = OptionOverlay.new
      overlay.options = { press: :through }
      error = assert_raises(Thaum::LayoutError) { app.summon(overlay) }

      assert_match(/backdrop\(press: :through\)/, error.message)
    end
  end

  def test_an_option_backdrop_does_not_take_is_refused_rather_than_ignored
    app = PadApp.new
    harness(app) do
      overlay = OptionOverlay.new
      overlay.options = { tint: :dim }
      error = assert_raises(Thaum::LayoutError) { app.summon(overlay) }

      assert_match(/backdrop\(tint:\)/, error.message)
    end
  end

  # A backdrop holds nothing to measure.
  def test_a_content_size_is_refused
    app = PadApp.new
    harness(app) do
      overlay = OptionOverlay.new
      overlay.options = { width: :content }
      error = assert_raises(Thaum::LayoutError) { app.summon(overlay) }

      assert_match(/backdrop\(width: :content\)/, error.message)
    end
  end

  # --- passing presses on ---

  def summon_passing(app, press)
    overlay, dismissed = summon_dialog(app)
    overlay.top_press = press
    overlay.repartition
    [overlay, dismissed]
  end

  def test_a_press_on_a_pass_backdrop_goes_to_the_layer_below_and_the_overlay_stays
    app = PadApp.new
    harness(app) do |h|
      overlay, dismissed = summon_passing(app, :pass)
      press(h, 2, 0)

      assert_equal [%i[a press]], app.log
      assert_empty dismissed
      assert_equal [overlay], app.thaum_overlays
    end
  end

  def test_a_drag_pressed_through_a_pass_backdrop_stays_with_its_captor_over_the_overlay
    app = PadApp.new
    harness(app) do |h|
      summon_passing(app, :pass)
      press(h, 2, 0)
      drag(h, 2, 1)
      release(h, 2, 1)

      assert_equal [%i[a press], %i[a drag], %i[a release]], app.log
    end
  end

  def test_moves_and_the_wheel_over_a_pass_backdrop_go_to_the_layer_below
    app = PadApp.new
    harness(app) do |h|
      summon_passing(app, :pass)
      h.mouse(action: :move, x: 2, y: 0)
      h.mouse(action: :scroll_down, x: 2, y: 0)

      assert_equal [%i[a move], %i[a scroll_down]], app.log
    end
  end

  def test_the_pointer_moving_from_a_sigil_onto_a_pass_backdrop_leaves_it_for_the_sigil_below
    app = PadApp.new
    harness(app) do |h|
      summon_passing(app, :pass)
      h.mouse(action: :move, x: 2, y: 1)
      h.mouse(action: :move, x: 2, y: 0)

      assert_equal [%i[x move], %i[x leave], %i[a move]], app.log
    end
  end

  def test_the_wheel_over_a_pass_backdrop_during_a_held_press_goes_to_the_layer_below
    app = PadApp.new
    harness(app) do |h|
      summon_passing(app, :pass)
      press(h, 2, 1)
      h.mouse(action: :scroll_down, x: 2, y: 0)

      assert_equal [%i[x press], %i[a scroll_down]], app.log
    end
  end

  def test_a_press_on_a_dismiss_and_pass_backdrop_dismisses_and_then_reaches_the_layer_below
    app = PadApp.new
    harness(app) do |h|
      overlay, dismissed = summon_passing(app, :dismiss_and_pass)
      press(h, 2, 0)
      release(h, 2, 0)

      assert_equal [overlay], dismissed
      assert_empty app.thaum_overlays
      assert_equal [%i[a press], %i[a release]], app.log
      assert_same app.a, h.focused
    end
  end

  def test_a_move_over_a_dismiss_and_pass_backdrop_goes_through_without_dismissing
    app = PadApp.new
    harness(app) do |h|
      overlay, dismissed = summon_passing(app, :dismiss_and_pass)
      h.mouse(action: :move, x: 2, y: 0)

      assert_empty dismissed
      assert_equal [overlay], app.thaum_overlays
      assert_equal [%i[a move]], app.log
    end
  end

  def test_one_press_dismisses_a_chain_of_dismiss_and_pass_overlays
    app = PadApp.new
    harness(app) do |h|
      lower, = summon_passing(app, :dismiss_and_pass)
      upper, = summon_passing(app, :dismiss_and_pass)
      dismissed_order = []
      [lower, upper].each { |o| o.define_singleton_method(:on_unmount) { dismissed_order << self } }
      press(h, 2, 0)

      assert_equal [upper, lower], dismissed_order
      assert_equal [%i[a press]], app.log
    end
  end

  def test_a_press_passed_by_a_dismiss_and_pass_backdrop_onto_a_dismiss_one_ends_both
    app = PadApp.new
    harness(app) do |h|
      dialog, dialog_dismissed = summon_dialog(app)
      menu, menu_dismissed = summon_passing(app, :dismiss_and_pass)
      press(h, 2, 0)

      assert_equal [menu], menu_dismissed
      assert_equal [dialog], dialog_dismissed
      assert_empty app.thaum_overlays
      assert_empty app.log
    end
  end

  # Row 1 of the overlay below is its Sigil; this one passes row 1 on.
  class PassRowOverlay
    include Thaum::Overlay

    def partition
      vertical do
        backdrop(height: 1)
        backdrop(height: 1, press: :pass)
        region(height: :fill) { nil }
      end
    end
  end

  def test_a_pass_backdrop_hands_the_press_to_a_sigil_in_the_overlay_below
    app = PadApp.new
    harness(app) do |h|
      lower, = summon_dialog(app)
      upper = PassRowOverlay.new
      app.summon(upper)
      press(h, 2, 1)
      press(h, 2, 0)

      assert_equal [%i[x press], %i[x leave]], app.log, "row 0 of the overlay on top blocks"
      assert_equal [lower, upper], app.thaum_overlays
    end
  end

  def test_a_dismiss_handler_that_summons_a_replacement_there_takes_the_press_no_further
    app = PadApp.new
    harness(app) do |h|
      replacement = DialogOverlay.new(app.log)
      replacement.top_press = :dismiss_and_pass
      overlay = DialogOverlay.new(app.log)
      overlay.top_press = :dismiss_and_pass
      app.summon(overlay) { |on| on.dismiss { app.summon(replacement) } }
      app.log.clear
      press(h, 2, 0)
      drag(h, 3, 0)

      assert_equal [replacement], app.thaum_overlays
      assert_empty app.log
    end
  end
end
