# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Focus and stack changes made from the callbacks an overlay's opening or
# ending triggers. Ported from the modal's re-entrancy tests, with the
# behaviour the overlay stack changes on purpose.
class TestOverlayReentrancy < Minitest::Test
  class Field
    include Thaum::Sigil

    attr_reader :hooks

    def initialize(name, log)
      @name = name
      @log = log
      @hooks = {}
    end

    def inspect = "#<Field #{@name}>"
    def focusable? = true

    def on(hook, &block)
      hooks[hook] = block
      self
    end

    %i[mount unmount focus blur].each do |hook|
      define_method(:"on_#{hook}") do
        @log << [hook, @name]
        hooks[hook]&.call
      end
    end

    def render(canvas:, theme:); end
  end

  class BaseApp
    include Thaum::App

    attr_reader :log, :base, :other

    def initialize
      @log = []
      @base = Field.new(:base, @log)
      @other = Field.new(:other, @log)
    end

    def partition
      vertical do
        region(height: 1) { base }
        region(height: 1) { other }
        region(height: :fill) { nil }
      end
    end
  end

  class OneOverlay
    include Thaum::Overlay

    attr_reader :item

    def initialize(item) = @item = item

    def partition
      field = item
      vertical do
        region(height: 1) { field }
        region(height: :fill) { nil }
      end
    end
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 6, &)
  def field(app, name) = Field.new(name, app.log)

  def assert_focus_from_closing_overlay_wins(hook)
    app = BaseApp.new
    harness(app) do |h|
      app.summon(OneOverlay.new(field(app, :a).on(hook) { app.focus(app.other) }))
      app.log.clear
      h.key(:escape)

      assert_same app.other, h.focused
      assert_equal([%i[focus other]], app.log.select { |(event, _)| event == :focus })

      # The base focus the App remembered must not come back with a later
      # overlay.
      app.summon(OneOverlay.new(field(app, :b)))
      h.key(:escape)

      assert_same app.other, h.focused
    end
  end

  def test_focus_from_a_closing_overlays_on_blur_wins_over_the_remembered_focus
    assert_focus_from_closing_overlay_wins(:blur)
  end

  def test_focus_from_a_closing_overlays_on_unmount_wins_over_the_remembered_focus
    assert_focus_from_closing_overlay_wins(:unmount)
  end

  def test_focus_from_the_covered_sigils_on_blur_takes_effect_when_its_layer_gets_the_keyboard_back
    app = BaseApp.new
    harness(app) do |h|
      app.base.on(:blur) { app.focus(app.other) }
      a = field(app, :a)
      app.log.clear
      app.summon(OneOverlay.new(a))

      assert_same a, h.focused
      assert_equal [%i[blur base], %i[mount a], %i[focus a]], app.log
      app.log.clear
      h.key(:escape)

      assert_same app.other, h.focused
      assert_equal [%i[blur a], %i[unmount a], %i[focus other]], app.log
    end
  end

  def test_an_overlay_summoned_again_from_its_own_on_blur_is_unmounted_and_mounted_again
    app = BaseApp.new
    harness(app) do |h|
      a = field(app, :a)
      overlay = OneOverlay.new(a)
      resummoned = false
      a.on(:blur) do
        app.summon(overlay) unless resummoned
        resummoned = true
      end
      app.summon(overlay)
      app.log.clear
      h.key(:escape)

      assert_equal [overlay], app.thaum_overlays
      assert_same a, h.focused
      assert_equal [%i[blur a], %i[unmount a], %i[mount a], %i[focus a]], app.log
    end
  end
end
