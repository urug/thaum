# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Raw input (keys, paste, mouse) that an overlay's Sigils leave unhandled
# bubbles to the overlay and ends there: the App's shortcuts do not fire
# under a dialog. Other events still bubble on past the overlay.
class TestOverlayInput < Minitest::Test
  Ping = Thaum::Event.define(:tag)

  # A focusable Sigil with the default handlers, which emit.
  class Field
    include Thaum::Sigil

    def initialize(name) = @name = name
    def inspect = "#<Field #{@name}>"
    def render(canvas:, theme:); end
  end

  class LoggingApp
    include Thaum::App

    attr_reader :log, :a

    def initialize
      @log = []
      @a = Field.new(:a)
    end

    def partition
      vertical do
        region(height: 1) { @a }
        region(height: :fill) { nil }
      end
    end

    def on_key(event)   = @log << [:app, event.key]
    def on_paste(event) = @log << [:app, event.text]
    def on_mouse(event) = @log << [:app, event.action]
    def on_event(event) = @log << [:app, event.tag]
  end

  # The given Sigils on rows 0, 1, ..., with the default handlers.
  class PlainOverlay
    include Thaum::Overlay

    attr_reader :items

    def initialize(*items) = @items = items

    def partition
      list = items
      vertical do
        list.each { |item| region(height: 1) { item } }
        region(height: :fill) { nil }
      end
    end
  end

  # Logs the raw input that reaches it.
  class LoggingOverlay < PlainOverlay
    attr_reader :log

    def initialize(*items)
      super
      @log = []
    end

    def on_key(event)   = @log << [:overlay, event.key]
    def on_paste(event) = @log << [:overlay, event.text]
  end

  # Takes the keyboard but starts with nothing focused.
  class UnfocusedOverlay < LoggingOverlay
    def initial_focus = nil
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 4, &)

  def test_a_key_the_overlay_leaves_unhandled_does_not_reach_the_app
    app = LoggingApp.new
    harness(app) do |h|
      app.summon(PlainOverlay.new(Field.new(:x)))
      h.key("q")

      assert_empty app.log
    end
  end

  def test_the_overlay_sees_the_keys_its_sigils_leave
    app = LoggingApp.new
    harness(app) do |h|
      overlay = LoggingOverlay.new(Field.new(:x))
      app.summon(overlay)
      h.key("q")

      assert_equal [[:overlay, "q"]], overlay.log
      assert_empty app.log
    end
  end

  def test_tab_reaches_the_overlay_after_moving_focus_inside_it
    app = LoggingApp.new
    harness(app) do |h|
      x = Field.new(:x)
      y = Field.new(:y)
      overlay = LoggingOverlay.new(x, y)
      app.summon(overlay)
      seen = []
      overlay.define_singleton_method(:on_key) { |event| seen << [event.key, h.focused] }
      h.key(:tab)

      assert_equal [[:tab, y]], seen
      assert_empty app.log
    end
  end

  def test_an_overlay_that_passes_tab_on_moves_focus_once
    app = LoggingApp.new
    harness(app) do |h|
      x = Field.new(:x)
      y = Field.new(:y)
      z = Field.new(:z)
      overlay = PlainOverlay.new(x, y, z)
      app.summon(overlay)
      overlay.define_singleton_method(:on_key) { |event| emit(event) }
      h.key(:tab)

      assert_same y, h.focused
      assert_equal [%i[app tab]], app.log
    end
  end

  def test_a_paste_the_overlay_leaves_unhandled_does_not_reach_the_app
    app = LoggingApp.new
    harness(app) do |h|
      app.summon(PlainOverlay.new(Field.new(:x)))
      h.paste("hi")

      assert_empty app.log
    end
  end

  def test_a_mouse_event_a_sigil_in_the_overlay_passes_on_stops_at_the_overlay
    app = LoggingApp.new
    harness(app) do
      x = Field.new(:x)
      app.summon(PlainOverlay.new(x))
      x.on_mouse(Thaum::MouseEvent.new(action: :press, button: :left, abs_x: 0, abs_y: 0))

      assert_empty app.log
    end
  end

  def test_other_events_from_the_overlay_still_bubble_on
    app = LoggingApp.new
    harness(app) do
      x = Field.new(:x)
      app.summon(PlainOverlay.new(x))
      x.emit(Ping.new(tag: :hello))

      assert_equal [%i[app hello]], app.log
    end
  end

  def test_with_nothing_focused_keys_and_pastes_go_to_the_overlay_holding_the_keyboard
    app = LoggingApp.new
    harness(app) do |h|
      overlay = UnfocusedOverlay.new(Field.new(:x))
      app.summon(overlay)

      assert_nil h.focused
      h.key("q")
      h.paste("hi")

      assert_equal [[:overlay, "q"], [:overlay, "hi"]], overlay.log
      assert_empty app.log
    end
  end

  def test_with_nothing_focused_tab_cycles_inside_the_overlay
    app = LoggingApp.new
    harness(app) do |h|
      x = Field.new(:x)
      app.summon(UnfocusedOverlay.new(x, Field.new(:y)))
      h.key(:tab)

      assert_same x, h.focused
    end
  end

  def test_keys_reach_the_app_under_an_overlay_that_does_not_take_the_keyboard
    app = LoggingApp.new
    harness(app) do |h|
      app.summon(PlainOverlay.new(Thaum::Text.new(content: "t")))
      h.key("q")

      assert_equal [[:app, "q"]], app.log
    end
  end

  def test_keys_reach_the_app_again_once_the_overlay_ends
    app = LoggingApp.new
    harness(app) do |h|
      overlay = app.summon(PlainOverlay.new(Field.new(:x)))
      overlay.dismiss
      h.key("q")

      assert_equal [[:app, "q"]], app.log
    end
  end
end
