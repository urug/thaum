# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# With an overlay open, the mouse belongs to the top overlay: a press on
# one of its Sigils goes to that Sigil, a press anywhere else in it goes to
# the overlay's on_mouse, and nothing reaches the layers below.
class TestOverlayMouse < Minitest::Test
  class Pad
    include Thaum::Sigil

    attr_accessor :hook

    def initialize(name, log, focusable: true)
      @name = name
      @log = log
      @focusable = focusable
    end

    def inspect = "#<Pad #{@name}>"
    def focusable? = @focusable

    def on_mouse(event)
      @log << [@name, event.action, event.x, event.y]
      hook&.call(event)
    end

    def on_mouse_leave = @log << [@name, :leave]
    def render(canvas:, theme:); end
  end

  class MouseApp
    include Thaum::App

    attr_reader :log, :a, :b

    def initialize
      @log = []
      @a = Pad.new(:a, @log)
      @b = Pad.new(:b, @log)
    end

    def partition
      vertical do
        region(height: 2) { @a }
        region(height: 1) { @b }
        region(height: :fill) { nil }
      end
    end

    def on_mouse(event) = @log << [:app, event.action]
  end

  # Its Sigils sit from row 1 down, one row each; row 0 and the rows below
  # them are empty.
  class PadOverlay
    include Thaum::Overlay

    attr_accessor :takes_keyboard

    def initialize(name, log, *items)
      @name = name
      @log = log
      @items = items
      @takes_keyboard = true
    end

    def inspect = "#<PadOverlay #{@name}>"

    def partition
      list = @items
      vertical do
        region(height: 1) { nil }
        list.each { |item| region(height: 1) { item } }
        region(height: :fill) { nil }
      end
    end

    def takes_keyboard? = takes_keyboard && super
    def on_mouse(event) = @log << [@name, event.action, event.x, event.y]
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 6, &)

  def pad(app, name, **) = Pad.new(name, app.log, **)

  def test_a_press_on_a_sigil_in_the_overlay_goes_to_it_and_not_below
    app = MouseApp.new
    harness(app) do |h|
      x = pad(app, :x)
      app.summon(PadOverlay.new(:o, app.log, x))
      app.log.clear
      h.mouse(action: :press, button: :left, x: 3, y: 1)

      assert_equal [[:x, :press, 3, 0]], app.log
    end
  end

  def test_a_press_elsewhere_in_the_overlay_goes_to_the_overlay_and_not_below
    app = MouseApp.new
    harness(app) do |h|
      app.summon(PadOverlay.new(:o, app.log, pad(app, :x)))
      app.log.clear
      h.mouse(action: :press, button: :left, x: 2, y: 0)
      h.mouse(action: :scroll_down, x: 2, y: 4)

      assert_equal [[:o, :press, 2, 0], [:o, :scroll_down, 2, 4]], app.log
    end
  end

  def test_the_top_overlay_gets_the_press
    app = MouseApp.new
    harness(app) do |h|
      app.summon(PadOverlay.new(:o1, app.log, pad(app, :x)))
      app.summon(PadOverlay.new(:o2, app.log))
      app.log.clear
      h.mouse(action: :press, button: :left, x: 3, y: 1)

      assert_equal [[:o2, :press, 3, 1]], app.log
    end
  end

  def test_a_press_focuses_a_focusable_sigil_in_the_overlay_holding_the_keyboard
    app = MouseApp.new
    harness(app) do |h|
      x = pad(app, :x)
      y = pad(app, :y)
      app.summon(PadOverlay.new(:o, app.log, x, y))
      h.mouse(action: :press, button: :left, x: 0, y: 2)

      assert_same y, h.focused
    end
  end

  def test_a_press_does_not_focus_a_sigil_in_an_overlay_that_does_not_take_the_keyboard
    app = MouseApp.new
    harness(app) do |h|
      h.mouse(action: :press, button: :left, x: 0, y: 0)
      x = pad(app, :x)
      overlay = PadOverlay.new(:o, app.log, x)
      overlay.takes_keyboard = false
      app.summon(overlay)
      app.log.clear
      h.mouse(action: :press, button: :left, x: 0, y: 1)

      assert_same app.a, h.focused
      assert_equal [[:x, :press, 0, 0]], app.log
    end
  end

  def test_the_drag_and_release_of_a_press_on_an_overlay_sigil_follow_it
    app = MouseApp.new
    harness(app) do |h|
      app.summon(PadOverlay.new(:o, app.log, pad(app, :x)))
      app.log.clear
      h.mouse(action: :press, button: :left, x: 1, y: 1)
      h.mouse(action: :drag, button: :left, x: 4, y: 3)
      h.mouse(action: :release, button: :left, x: 4, y: 3)

      assert_equal [[:x, :press, 1, 0], %i[x leave], [:x, :drag, 4, 2], [:x, :release, 4, 2]], app.log
    end
  end

  def test_the_drag_and_release_of_a_press_on_the_overlay_itself_follow_it
    app = MouseApp.new
    harness(app) do |h|
      app.summon(PadOverlay.new(:o, app.log, pad(app, :x)))
      app.log.clear
      h.mouse(action: :press, button: :left, x: 1, y: 0)
      h.mouse(action: :drag, button: :left, x: 1, y: 1)
      h.mouse(action: :release, button: :left, x: 1, y: 1)

      assert_equal [[:o, :press, 1, 0], [:o, :drag, 1, 1], [:o, :release, 1, 1]], app.log
    end
  end

  def test_the_rest_of_a_press_on_an_overlay_that_has_ended_goes_nowhere
    app = MouseApp.new
    harness(app) do |h|
      overlay = PadOverlay.new(:o, app.log, pad(app, :x))
      app.summon(overlay)
      h.mouse(action: :press, button: :left, x: 1, y: 0)
      overlay.dismiss
      app.log.clear
      h.mouse(action: :drag, button: :left, x: 1, y: 0)
      h.mouse(action: :release, button: :left, x: 1, y: 0)

      assert_empty app.log
    end
  end

  def test_summoning_an_overlay_mid_press_ends_the_press_below
    app = MouseApp.new
    harness(app) do |h|
      overlay = PadOverlay.new(:o, app.log, pad(app, :x))
      app.a.hook = ->(event) { app.a.summon(overlay) if event.action == :press }
      h.mouse(action: :press, button: :left, x: 1, y: 0)
      h.mouse(action: :drag, button: :left, x: 1, y: 0)
      h.mouse(action: :release, button: :left, x: 1, y: 0)

      assert_equal [[:a, :press, 1, 0], %i[a leave]], app.log
    end
  end

  def test_an_overlay_summoned_by_the_focus_a_press_gives_takes_the_press_from_the_covered_sigil
    app = MouseApp.new
    harness(app) do |h|
      overlay = PadOverlay.new(:o, app.log, pad(app, :x))
      app.b.define_singleton_method(:on_focus) { summon(overlay) }
      h.mouse(action: :press, button: :left, x: 1, y: 2)
      h.mouse(action: :drag, button: :left, x: 1, y: 2)
      h.mouse(action: :release, button: :left, x: 1, y: 2)

      assert_equal [overlay], app.thaum_overlays
      assert_empty app.log
    end
  end

  class LeaveButton < Thaum::Button
    attr_reader :leaves

    def initialize(**)
      super
      @leaves = 0
    end

    def on_mouse_leave
      @leaves += 1
      super
    end
  end

  class ButtonApp
    include Thaum::App

    attr_reader :log, :button

    def initialize
      @log = []
      @button = LeaveButton.new(label: "Save")
    end

    def partition
      button = @button
      vertical do
        region(height: 1) { button }
        region(height: :fill) { nil }
      end
    end
  end

  # Hover is refreshed only by mouse events: an overlay opened from code
  # while the pointer is still leaves the covered Button hovered, and the
  # next mouse event is what tells it the pointer has gone.
  def test_a_hovered_button_covered_by_an_overlay_stays_hovered_until_the_next_mouse_event
    app = ButtonApp.new
    harness(app) do |h|
      h.mouse(action: :move, x: 1, y: 0)

      assert_predicate app.button, :hovered?
      app.summon(PadOverlay.new(:o, app.log, pad(app, :x)))

      assert_predicate app.button, :hovered?
      assert_equal 0, app.button.leaves
      h.mouse(action: :move, x: 1, y: 0)

      refute_predicate app.button, :hovered?
      assert_equal 1, app.button.leaves
    end
  end

  def test_an_overlay_sigil_hears_the_pointer_leave
    app = MouseApp.new
    harness(app) do |h|
      app.summon(PadOverlay.new(:o, app.log, pad(app, :x)))
      app.log.clear
      h.mouse(action: :move, x: 1, y: 1)
      h.mouse(action: :move, x: 1, y: 3)

      assert_equal [[:x, :move, 1, 0], %i[x leave], [:o, :move, 1, 3]], app.log
    end
  end
end
