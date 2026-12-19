# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Exactly one layer holds the keyboard: the topmost overlay that takes
# focus, or else the App. An overlay takes focus when it has a focusable
# Sigil. Opening one blurs the Sigil that had the keyboard and focuses the
# overlay's initial_focus; Tab then cycles inside the overlay only.
class TestOverlayFocus < Minitest::Test
  # A focusable Sigil that logs its focus callbacks as [hook, name].
  class Field
    include Thaum::Sigil

    attr_reader :name

    def initialize(name, log)
      @name = name
      @log  = log
    end

    def on_focus = @log << [:focus, @name]
    def on_blur  = @log << [:blur, @name]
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

  # The given Sigils on rows 0, 1, ...
  class ListOverlay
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

  # Starts on its last item.
  class LastFirstOverlay < ListOverlay
    def initial_focus = items.last
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 4, &)

  def test_opening_an_overlay_blurs_the_app_and_focuses_the_overlays_first_focusable_sigil
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      y = Field.new(:y, app.log)
      app.log.clear
      app.thaum_open_overlay(ListOverlay.new(Thaum::Text.new(content: "t"), x, y))

      assert_equal [%i[blur a], %i[focus x]], app.log
      assert_same x, h.focused
      assert_predicate x, :focused?
      refute_predicate app.a, :focused?
    end
  end

  def test_an_overlay_can_choose_its_initial_focus
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      y = Field.new(:y, app.log)
      app.thaum_open_overlay(LastFirstOverlay.new(x, y))

      assert_same y, h.focused
    end
  end

  def test_tab_cycles_inside_the_overlay_and_wraps_without_reaching_the_app
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      y = Field.new(:y, app.log)
      app.thaum_open_overlay(ListOverlay.new(x, y))

      h.key(:tab)

      assert_same y, h.focused
      h.key(:tab)

      assert_same x, h.focused
      h.key(:tab, shift: true)

      assert_same y, h.focused
    end
  end

  def test_focus_next_and_prev_cycle_inside_the_overlay
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      y = Field.new(:y, app.log)
      app.thaum_open_overlay(ListOverlay.new(x, y))

      app.focus_next

      assert_same y, h.focused
      app.focus_next

      assert_same x, h.focused
      app.focus_prev

      assert_same y, h.focused
    end
  end

  def test_focus_moves_to_another_sigil_in_the_overlay
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      y = Field.new(:y, app.log)
      app.thaum_open_overlay(ListOverlay.new(x, y))
      app.log.clear

      app.focus(y)

      assert_same y, h.focused
      assert_equal [%i[blur x], %i[focus y]], app.log
    end
  end

  def test_focusing_a_covered_sigil_leaves_the_keyboard_in_the_overlay
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      app.thaum_open_overlay(ListOverlay.new(x))
      app.log.clear

      app.focus(app.b)

      assert_same x, h.focused
      assert_empty app.log
    end
  end

  def test_an_overlay_with_nothing_focusable_leaves_the_keyboard_where_it_was
    app = FieldsApp.new
    harness(app) do |h|
      app.log.clear
      app.thaum_open_overlay(ListOverlay.new(Thaum::Text.new(content: "toast")))

      assert_same app.a, h.focused
      assert_empty app.log
    end
  end

  def test_an_overlay_can_decline_focus
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      overlay = ListOverlay.new(x)
      overlay.define_singleton_method(:focusable?) { false }
      app.log.clear
      app.thaum_open_overlay(overlay)

      assert_same app.a, h.focused
      assert_empty app.log
    end
  end
end
