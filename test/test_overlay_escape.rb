# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Escape takes the same path as any key. If it reaches the overlay
# unhandled, the overlay dismisses itself. A Sigil can use Escape first,
# and an overlay can keep it by handling it in its own on_key.
class TestOverlayEscape < Minitest::Test
  # A focusable Sigil with the default handlers, which emit.
  class Field
    include Thaum::Sigil

    def initialize(name) = @name = name
    def inspect = "#<Field #{@name}>"
    def render(canvas:, theme:); end
  end

  # Clears itself on Escape, as a search field would.
  class ClearingField < Field
    attr_reader :cleared

    def on_key(event)
      return super unless event.key == :escape

      @cleared = true
    end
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

    def on_key(event) = @log << [:app, event.key]
  end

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

  # Handles "s" and passes every other key to super.
  class SavingOverlay < PlainOverlay
    attr_reader :saved

    def on_key(event)
      return super unless event.key == "s"

      @saved = true
    end
  end

  # Handles every key itself, Escape included.
  class StubbornOverlay < PlainOverlay
    def on_key(event); end
  end

  class UnfocusedOverlay < PlainOverlay
    def initial_focus = nil
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 4, &)

  def summon_logged(app, overlay)
    got = []
    app.summon(overlay) do |on|
      on.conclude { |value| got << [:concluded, value] }
      on.dismiss  { got << :dismissed }
    end
    got
  end

  def test_an_unhandled_escape_dismisses_the_overlay
    app = LoggingApp.new
    harness(app) do |h|
      got = summon_logged(app, PlainOverlay.new(Field.new(:x)))
      h.key(:escape)

      assert_equal [:dismissed], got
      assert_empty app.thaum_overlays
      assert_same app.a, h.focused
      assert_empty app.log
    end
  end

  def test_a_sigil_that_handles_escape_keeps_the_overlay_open
    app = LoggingApp.new
    harness(app) do |h|
      field = ClearingField.new(:x)
      got = summon_logged(app, PlainOverlay.new(field))
      h.key(:escape)

      assert field.cleared
      assert_empty got
      assert_equal 1, app.thaum_overlays.size
    end
  end

  def test_an_overlay_that_handles_escape_itself_stays_open
    app = LoggingApp.new
    harness(app) do |h|
      got = summon_logged(app, StubbornOverlay.new(Field.new(:x)))
      h.key(:escape)

      assert_empty got
      assert_equal 1, app.thaum_overlays.size
    end
  end

  def test_an_overlay_that_passes_unhandled_keys_to_super_is_dismissed_by_escape
    app = LoggingApp.new
    harness(app) do |h|
      overlay = SavingOverlay.new(Field.new(:x))
      got = summon_logged(app, overlay)
      h.key("s")

      assert overlay.saved
      assert_empty got
      h.key(:escape)

      assert_equal [:dismissed], got
    end
  end

  def test_escape_with_a_modifier_does_not_dismiss
    app = LoggingApp.new
    harness(app) do |h|
      got = summon_logged(app, PlainOverlay.new(Field.new(:x)))
      h.key(:escape, alt: true)
      h.key(:escape, ctrl: true)
      h.key(:escape, shift: true)

      assert_empty got
      assert_equal 1, app.thaum_overlays.size
    end
  end

  def test_escape_dismisses_an_overlay_holding_the_keyboard_with_nothing_focused
    app = LoggingApp.new
    harness(app) do |h|
      got = summon_logged(app, UnfocusedOverlay.new(Field.new(:x)))
      h.key(:escape)

      assert_equal [:dismissed], got
      assert_same app.a, h.focused
    end
  end

  def test_escape_goes_to_the_app_under_an_overlay_that_does_not_take_the_keyboard
    app = LoggingApp.new
    harness(app) do |h|
      got = summon_logged(app, PlainOverlay.new(Thaum::Text.new(content: "t")))
      h.key(:escape)

      assert_empty got
      assert_equal [%i[app escape]], app.log
    end
  end

  def test_escape_dismisses_only_the_top_overlay
    app = LoggingApp.new
    harness(app) do |h|
      lower = summon_logged(app, PlainOverlay.new(Field.new(:x)))
      y = Field.new(:y)
      upper = summon_logged(app, PlainOverlay.new(y))
      h.key(:escape)

      assert_equal [:dismissed], upper
      assert_empty lower
      assert_equal 1, app.thaum_overlays.size
      refute_same y, h.focused
    end
  end
end
