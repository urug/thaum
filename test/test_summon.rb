# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# summon(overlay) { |on| on.conclude { |value| ... }; on.dismiss { ... } }
# opens an overlay. The overlay ends by calling conclude(value) or dismiss;
# the matching handler runs once the overlay has left the stack and before
# the layer below gets the keyboard back.
class TestSummon < Minitest::Test
  class RecordingSink
    attr_reader :lines

    def initialize = @lines = []
    def open = self
    def write(line) = (@lines << line) && nil
    def close = nil
  end

  # A focusable Sigil that logs its callbacks as [hook, name].
  class Field
    include Thaum::Sigil

    attr_reader :name
    attr_accessor :on_blur_hook

    def initialize(name, log)
      @name = name
      @log  = log
    end

    def on_focus = @log << [:focus, @name]

    def on_blur
      @log << [:blur, @name]
      on_blur_hook&.call
    end

    def on_unmount = @log << [:unmount, @name]
    def inspect = "#<Field #{@name}>"
    def render(canvas:, theme:); end
  end

  class FieldsApp
    include Thaum::App

    attr_reader :log, :a, :b

    def initialize
      @log = []
      @a = Field.new(:a, @log)
      @b = Field.new(:b, @log)
    end

    def partition
      vertical do
        region(height: 1) { @a }
        region(height: 1) { @b }
        region(height: :fill) { nil }
      end
    end
  end

  # One Field on row 0.
  class FieldOverlay
    include Thaum::Overlay

    attr_reader :field

    def initialize(field) = @field = field

    # Stands in for the user picking a value in the overlay: conclude is
    # private, so the overlay concludes itself through its own method.
    def answer(value) = conclude(value)

    def partition
      item = field
      vertical do
        region(height: 1) { item }
        region(height: :fill) { nil }
      end
    end
  end

  def setup
    Thaum::Log.sink = (@sink = RecordingSink.new)
  end

  def teardown
    Thaum::Log.sink = nil
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 5, &)

  def overlay_for(app, name = :x) = FieldOverlay.new(Field.new(name, app.log))

  def test_summon_opens_the_overlay_and_returns_it
    app = FieldsApp.new
    harness(app) do |h|
      overlay = overlay_for(app)

      assert_same overlay, app.summon(overlay)
      assert_equal [overlay], app.thaum_overlays
      assert_same overlay.field, h.focused
    end
  end

  def test_conclude_ends_the_overlay_and_runs_the_conclude_handler_with_the_value
    app = FieldsApp.new
    harness(app) do |h|
      overlay = overlay_for(app)
      got = []
      app.summon(overlay) do |on|
        on.conclude { |value| got << [:concluded, value] }
        on.dismiss  { got << [:dismissed] }
      end
      overlay.answer(42)

      assert_equal [[:concluded, 42]], got
      assert_empty app.thaum_overlays
      assert_same app.a, h.focused
    end
  end

  def test_dismiss_ends_the_overlay_and_runs_the_dismiss_handler
    app = FieldsApp.new
    harness(app) do
      overlay = overlay_for(app)
      got = []
      app.summon(overlay) do |on|
        on.conclude { |value| got << [:concluded, value] }
        on.dismiss  { got << [:dismissed] }
      end
      overlay.dismiss

      assert_equal [[:dismissed]], got
      assert_empty app.thaum_overlays
    end
  end

  def test_an_overlay_summoned_without_handlers_still_ends
    app = FieldsApp.new
    harness(app) do |h|
      concluded = overlay_for(app, :x)
      dismissed = overlay_for(app, :y)
      app.summon(concluded) { |on| on.dismiss { flunk "dismiss handler ran on conclude" } }
      concluded.answer(:ok)
      app.summon(dismissed)
      dismissed.dismiss

      assert_empty app.thaum_overlays
      assert_same app.a, h.focused
    end
  end

  def test_the_handler_runs_after_the_overlay_has_unmounted_and_before_the_keyboard_returns
    app = FieldsApp.new
    harness(app) do
      overlay = overlay_for(app)
      app.summon(overlay) { |on| on.conclude { app.log << [:handler, app.thaum_overlays.size] } }
      app.log.clear
      overlay.answer(nil)

      assert_equal [%i[blur x], %i[unmount x], [:handler, 0], %i[focus a]], app.log
    end
  end

  def test_a_conclude_handler_that_summons_the_next_overlay_gives_it_the_keyboard_without_touching_the_layer_below
    app = FieldsApp.new
    harness(app) do |h|
      first  = overlay_for(app, :x)
      second = overlay_for(app, :y)
      app.focus(app.b)
      app.summon(first) { |on| on.conclude { app.summon(second) } }
      app.log.clear
      first.answer(true)

      assert_equal [%i[blur x], %i[unmount x], %i[focus y]], app.log
      assert_same second.field, h.focused
      second.dismiss

      assert_same app.b, h.focused
    end
  end

  def test_a_handler_that_focuses_a_sigil_below_wins_over_the_one_the_layer_remembered
    app = FieldsApp.new
    harness(app) do |h|
      overlay = overlay_for(app)
      app.focus(app.b)
      app.summon(overlay) { |on| on.dismiss { app.focus(app.a) } }
      app.log.clear
      overlay.dismiss

      assert_equal [%i[blur x], %i[unmount x], %i[focus a]], app.log
      assert_same app.a, h.focused
    end
  end

  def test_ending_an_overlay_twice_runs_one_handler_once
    app = FieldsApp.new
    harness(app) do
      overlay = overlay_for(app)
      got = []
      app.summon(overlay) do |on|
        on.conclude { |value| got << value }
        on.dismiss  { got << :dismissed }
      end
      overlay.answer(1)
      overlay.answer(2)
      overlay.dismiss

      assert_equal [1], got
    end
  end

  # Quitting is not an ending: cleanup outside the process belongs to
  # shutdown, not to on.dismiss.
  def test_quitting_with_an_overlay_open_runs_neither_handler
    app = FieldsApp.new
    harness(app) do |h|
      overlay = overlay_for(app)
      got = []
      app.summon(overlay) do |on|
        on.conclude { |value| got << [:concluded, value] }
        on.dismiss  { got << [:dismissed] }
      end
      h.key("c", ctrl: true)

      refute_predicate h, :running?
      assert_empty got
      assert_equal [overlay], app.thaum_overlays
    end
  end

  def test_quitting_with_an_overlay_summoned_from_an_overlay_runs_no_handler_in_the_stack
    app = FieldsApp.new
    harness(app) do |h|
      first  = overlay_for(app, :x)
      second = overlay_for(app, :y)
      got = []
      app.summon(first) do |on|
        on.conclude { |value| got << [:first_concluded, value] }
        on.dismiss  { got << [:first_dismissed] }
      end
      first.summon(second) do |on|
        on.conclude { |value| got << [:second_concluded, value] }
        on.dismiss  { got << [:second_dismissed] }
      end
      h.key("c", ctrl: true)

      refute_predicate h, :running?
      assert_empty got
      assert_equal [first, second], app.thaum_overlays
    end
  end

  def test_ending_an_overlay_from_inside_its_own_ending_does_nothing_more
    app = FieldsApp.new
    harness(app) do
      overlay = overlay_for(app)
      got = []
      app.summon(overlay) do |on|
        on.conclude do |value|
          got << value
          app.log << [:handler]
        end
        on.dismiss { got << :dismissed }
      end
      overlay.field.on_blur_hook = -> { overlay.dismiss }
      app.log.clear
      overlay.answer(1)

      assert_equal [1], got
      assert_equal [%i[blur x], %i[unmount x], [:handler], %i[focus a]], app.log
      assert_empty app.thaum_overlays
    end
  end

  def test_ending_an_overlay_that_was_never_summoned_does_nothing
    app = FieldsApp.new
    harness(app) do |h|
      overlay = overlay_for(app)
      overlay.answer(1)
      overlay.dismiss

      assert_empty app.thaum_overlays
      assert_same app.a, h.focused
    end
  end

  def test_summoning_an_open_overlay_again_does_nothing
    app = FieldsApp.new
    harness(app) do
      overlay = overlay_for(app)
      got = []
      app.summon(overlay) { |on| on.conclude { got << :first } }
      app.log.clear

      assert_same overlay, app.summon(overlay) { |on| on.conclude { got << :second } }
      assert_empty app.log
      assert_equal [overlay], app.thaum_overlays
      overlay.answer(nil)

      assert_equal [:first], got
    end
  end

  def test_a_handler_that_raises_is_logged_and_the_overlay_still_ends
    app = FieldsApp.new
    harness(app) do |h|
      overlay = overlay_for(app)
      app.summon(overlay) { |on| on.conclude { raise "boom" } }
      overlay.answer(nil)

      assert_empty app.thaum_overlays
      assert_same app.a, h.focused
      assert(@sink.lines.any? { |line| line.include?("boom") }, @sink.lines.inspect)
    end
  end
end
