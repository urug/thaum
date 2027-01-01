# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Sigil#in_keyboard_layer? is true while the Sigil's layer (its thaum_root:
# the App or an open Overlay) is the one holding the keyboard, focused or
# not. It lets on_blur tell an Overlay covering the Sigil from a real leave:
# an Overlay that takes the keyboard holds it before the covered Sigil's
# on_blur runs, while Tab, a click, focus from code and the Sigil's own
# Overlay ending blur it with its layer still holding the keyboard.
class TestSigilInKeyboardLayer < Minitest::Test
  # A focusable Sigil that records in_keyboard_layer? in each on_blur.
  class Field
    include Thaum::Sigil

    attr_reader :blurs

    def initialize = @blurs = []
    def on_blur = @blurs << in_keyboard_layer?
    def render(canvas:, theme:); end
  end

  class FieldsApp
    include Thaum::App

    attr_reader :a, :b
    attr_accessor :show_b

    def initialize
      @a = Field.new
      @b = Field.new
      @show_b = true
    end

    def partition
      a = @a
      b = @show_b ? @b : nil
      vertical do
        region(height: 1) { a }
        region(height: 1) { b }
        region(height: :fill) { nil }
      end
    end
  end

  # The given Sigils on rows 0, 1, ...
  class ListOverlay
    include Thaum::Overlay

    def initialize(*items) = @items = items

    def partition
      list = @items
      vertical do
        list.each { |item| region(height: 1) { item } }
        region(height: :fill) { nil }
      end
    end

    def finish = conclude(:done)
  end

  # Opens without taking the keyboard.
  class PassiveOverlay < ListOverlay
    def takes_keyboard? = false
  end

  # An always-on-top root, opened as the toaster is, holding a Sigil. Its
  # takes_keyboard? is left true: a top root never holds the keyboard anyway.
  class TopRow < ListOverlay; end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 4, &)

  def test_true_for_every_sigil_in_the_app_while_the_app_holds_the_keyboard
    app = FieldsApp.new
    harness(app) do |h|
      assert_same app.a, h.focused
      assert_predicate app.a, :in_keyboard_layer?
      assert_predicate app.b, :in_keyboard_layer?
    end
  end

  def test_false_for_a_sigil_with_no_app
    refute_predicate Field.new, :in_keyboard_layer?
  end

  def test_false_for_a_sigil_repartitioned_out_of_the_tree
    app = FieldsApp.new
    harness(app) do
      app.show_b = false
      app.repartition

      refute_predicate app.b, :in_keyboard_layer?
    end
  end

  def test_under_an_overlay_that_takes_the_keyboard_only_the_overlays_sigils_answer_true
    app = FieldsApp.new
    harness(app) do
      x = Field.new
      y = Field.new
      app.summon(ListOverlay.new(x, y))

      refute_predicate app.a, :in_keyboard_layer?
      refute_predicate app.b, :in_keyboard_layer?
      assert_predicate x, :in_keyboard_layer?
      assert_predicate y, :in_keyboard_layer?
    end
  end

  def test_the_app_keeps_the_keyboard_under_an_overlay_that_does_not_take_it
    app = FieldsApp.new
    harness(app) do
      x = Field.new
      app.summon(PassiveOverlay.new(x))

      assert_predicate app.a, :in_keyboard_layer?
      refute_predicate x, :in_keyboard_layer?
    end
  end

  def test_false_in_the_toasters_tree_which_never_holds_the_keyboard
    app = FieldsApp.new
    harness(app) do
      t = Field.new
      app.thaum_open_top_root(TopRow.new(t))

      refute_predicate t, :in_keyboard_layer?
      assert_predicate app.a, :in_keyboard_layer?
    end
  end

  def test_false_for_a_sigil_whose_overlay_has_ended
    app = FieldsApp.new
    harness(app) do
      x = Field.new
      overlay = ListOverlay.new(x)
      app.summon(overlay)
      overlay.dismiss

      refute_predicate x, :in_keyboard_layer?
      assert_predicate app.a, :in_keyboard_layer?
    end
  end

  def test_false_in_the_on_blur_caused_by_an_overlay_taking_the_keyboard
    app = FieldsApp.new
    harness(app) do
      app.summon(ListOverlay.new(Field.new))

      assert_equal [false], app.a.blurs
    end
  end

  def test_true_in_the_on_blur_caused_by_tab
    app = FieldsApp.new
    harness(app) do |h|
      h.key(:tab)

      assert_same app.b, h.focused
      assert_equal [true], app.a.blurs
    end
  end

  def test_true_in_the_on_blur_caused_by_a_click
    app = FieldsApp.new
    harness(app) do |h|
      h.mouse(action: :press, button: :left, x: 0, y: 1)
      h.mouse(action: :release, button: :left, x: 0, y: 1)

      assert_same app.b, h.focused
      assert_equal [true], app.a.blurs
    end
  end

  def test_true_in_the_on_blur_caused_by_focus_from_code
    app = FieldsApp.new
    harness(app) do |h|
      app.focus(app.b)

      assert_same app.b, h.focused
      assert_equal [true], app.a.blurs
    end
  end

  def test_true_in_the_on_blur_when_the_sigils_own_overlay_ends
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new
      overlay = ListOverlay.new(x)
      app.summon(overlay)
      overlay.finish

      assert_equal [true], x.blurs
      assert_same app.a, h.focused
    end
  end

  def test_true_in_the_on_blur_when_a_repartition_removes_the_focused_sigil
    app = FieldsApp.new
    harness(app) do |h|
      h.key(:tab)
      app.show_b = false
      app.repartition

      assert_equal [true], app.b.blurs
      assert_same app.a, h.focused
    end
  end
end
