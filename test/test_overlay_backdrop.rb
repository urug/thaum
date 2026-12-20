# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# backdrop(...) in an overlay's partition reserves see-through space where
# the mouse is eaten: nothing below gets it and neither does the overlay.
# A press on a press: :dismiss backdrop dismisses the overlay; the default,
# press: :block, only eats it. A plain empty region is not backdrop: a
# press there goes to the overlay's on_mouse.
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

  def open_dialog(app)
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
      overlay, dismissed = open_dialog(app)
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
      overlay, dismissed = open_dialog(app)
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
      _, dismissed = open_dialog(app)
      press(h, 2, 4)

      assert_empty dismissed
      assert_equal [%i[o press]], app.log
    end
  end

  def test_moves_and_the_wheel_over_a_dismiss_backdrop_are_eaten_and_do_not_dismiss
    app = PadApp.new
    harness(app) do |h|
      overlay, dismissed = open_dialog(app)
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
      open_dialog(app)
      h.mouse(action: :move, x: 2, y: 1)
      h.mouse(action: :move, x: 2, y: 2)

      assert_equal [%i[x move], %i[x leave]], app.log
    end
  end

  def test_the_wheel_over_a_backdrop_during_a_held_press_is_eaten
    app = PadApp.new
    harness(app) do |h|
      open_dialog(app)
      press(h, 2, 1)
      h.mouse(action: :scroll_down, x: 2, y: 2)

      assert_equal [%i[x press]], app.log
    end
  end

  def test_backdrops_follow_a_resize
    app = PadApp.new
    harness(app) do |h|
      overlay, dismissed = open_dialog(app)
      overlay.top_height = "50%"
      h.resize(10, 8)
      press(h, 2, 3)

      assert_equal [overlay], dismissed
    end
  end

  def test_a_partition_that_raises_keeps_the_previous_backdrops
    app = PadApp.new
    harness(app) do |h|
      overlay, dismissed = open_dialog(app)
      overlay.broken = true
      _, err = capture_io { overlay.repartition }

      assert_match(/broken partition/, err)
      press(h, 2, 0)

      assert_equal [overlay], dismissed
    end
  end

  def test_press_must_be_block_or_dismiss
    app = PadApp.new
    harness(app) do
      overlay = OptionOverlay.new
      overlay.options = { press: :pass }
      error = assert_raises(Thaum::LayoutError) { app.summon(overlay) }

      assert_match(/backdrop\(press: :pass\)/, error.message)
    end
  end

  def test_an_option_backdrop_does_not_take_is_refused_rather_than_ignored
    app = PadApp.new
    harness(app) do
      overlay = OptionOverlay.new
      overlay.options = { style: :dim }
      error = assert_raises(Thaum::LayoutError) { app.summon(overlay) }

      assert_match(/backdrop\(style:\)/, error.message)
    end
  end
end
