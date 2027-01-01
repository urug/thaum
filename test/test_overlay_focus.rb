# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Exactly one layer holds the keyboard: the topmost overlay that took the
# keyboard when it opened, or else the App. An overlay takes the keyboard
# when it has a focusable Sigil, unless its takes_keyboard? says otherwise.
# Summoning one blurs the Sigil that had the keyboard and focuses the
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

  def test_summoning_an_overlay_blurs_the_app_and_focuses_the_overlays_first_focusable_sigil
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      y = Field.new(:y, app.log)
      app.log.clear
      app.summon(ListOverlay.new(Thaum::Text.new(content: "t"), x, y))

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
      app.summon(LastFirstOverlay.new(x, y))

      assert_same y, h.focused
    end
  end

  # As the App keeps a focus its own on_mount chose.
  def test_an_overlay_keeps_a_focus_its_on_mount_chose
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      y = Field.new(:y, app.log)
      overlay = ListOverlay.new(x, y)
      overlay.define_singleton_method(:on_mount) { thaum_app.focus(y) }
      app.log.clear
      app.summon(overlay)

      assert_same y, h.focused
      assert_equal [%i[blur a], %i[focus y]], app.log
    end
  end

  def test_tab_cycles_inside_the_overlay_and_wraps_without_reaching_the_app
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      y = Field.new(:y, app.log)
      app.summon(ListOverlay.new(x, y))

      h.key(:tab)

      assert_same y, h.focused
      h.key(:tab)

      assert_same x, h.focused
      h.key(:tab, shift: true)

      assert_same y, h.focused
    end
  end

  # An Octagram grouping the given Sigils, top to bottom.
  class Group
    include Thaum::Octagram

    def initialize(*items) = @items = items

    def partition
      list = @items
      vertical { list.each { |item| region(height: 1) { item } } }
    end
  end

  # Tab leaving an Octagram inside an overlay bubbles to the overlay and
  # wraps there, following the overlay's focus_order, which lists the
  # Octagram's Sigils after z.
  def test_tab_out_of_an_octagram_in_an_overlay_wraps_within_the_overlay
    app = FieldsApp.new
    harness(app) do |h|
      x, y, z = %i[x y z].map { |n| Field.new(n, app.log) }
      overlay = ListOverlay.new(Group.new(x, y), z)
      overlay.define_singleton_method(:focus_order) { [z, x, y] }
      app.summon(overlay)
      app.focus(x)

      seen = [h.focused] + Array.new(4) { h.key(:tab).then { h.focused } }
      assert_equal [x, y, z, x, y], seen

      seen = [h.focused] + Array.new(4) { h.key(:tab, shift: true).then { h.focused } }
      assert_equal [y, x, z, y, x], seen
    end
  end

  def test_focus_next_and_prev_cycle_inside_the_overlay
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      y = Field.new(:y, app.log)
      app.summon(ListOverlay.new(x, y))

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
      app.summon(ListOverlay.new(x, y))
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
      app.summon(ListOverlay.new(x))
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
      app.summon(ListOverlay.new(Thaum::Text.new(content: "toast")))

      assert_same app.a, h.focused
      assert_empty app.log
    end
  end

  def test_an_overlay_can_decline_focus
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      overlay = ListOverlay.new(x)
      overlay.define_singleton_method(:takes_keyboard?) { false }
      app.log.clear
      app.summon(overlay)

      assert_same app.a, h.focused
      assert_empty app.log
    end
  end

  # --- dismissing -----------------------------------------------------------

  def test_dismissing_the_overlay_gives_the_keyboard_back_to_the_sigil_it_covered
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      overlay = ListOverlay.new(x)
      app.summon(overlay)
      app.log.clear

      overlay.dismiss

      assert_equal [%i[blur x], %i[focus a]], app.log
      assert_same app.a, h.focused
    end
  end

  def test_focusing_a_covered_sigil_takes_effect_when_its_layer_gets_the_keyboard_back
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      overlay = ListOverlay.new(x)
      app.summon(overlay)
      app.focus(app.b)
      app.log.clear

      overlay.dismiss

      assert_equal [%i[blur x], %i[focus b]], app.log
      assert_same app.b, h.focused
    end
  end

  def test_dismissing_an_overlay_that_never_took_focus_leaves_the_keyboard_alone
    app = FieldsApp.new
    harness(app) do |h|
      overlay = ListOverlay.new(Thaum::Text.new(content: "toast"))
      app.summon(overlay)
      app.log.clear

      overlay.dismiss

      assert_empty app.log
      assert_same app.a, h.focused
    end
  end

  def test_dismissing_a_covered_overlay_leaves_the_keyboard_with_the_one_on_top
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      y = Field.new(:y, app.log)
      lower = ListOverlay.new(x)
      upper = ListOverlay.new(y)
      app.summon(lower)
      app.summon(upper)
      app.log.clear

      lower.dismiss

      assert_empty app.log
      assert_same y, h.focused

      upper.dismiss

      assert_equal [%i[blur y], %i[focus a]], app.log
      assert_same app.a, h.focused
    end
  end

  def test_dismissing_the_top_overlay_gives_the_keyboard_to_the_one_below
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      y = Field.new(:y, app.log)
      lower = ListOverlay.new(x)
      upper = ListOverlay.new(y)
      app.summon(lower)
      app.summon(upper)
      app.log.clear

      upper.dismiss

      assert_equal [%i[blur y], %i[focus x]], app.log
      assert_same x, h.focused
    end
  end

  # --- the keyboard layer moves only when an overlay opens or ends ----------

  # A Field that also logs the keys it gets and its on_unmount.
  class KeyField < Field
    def on_key(event) = @log << [:key, @name, event.key]
    def on_unmount = @log << [:unmount, @name]
  end

  # Rows 0 and 1: a press: :pass backdrop over the App's a and b. Row 2:
  # the overlay's Sigil.
  class PassOverlay
    include Thaum::Overlay

    def initialize(item) = @item = item

    def partition
      item = @item
      vertical do
        backdrop(height: 2, press: :pass)
        region(height: 1) { item }
        region(height: :fill) { nil }
      end
    end
  end

  def test_a_click_through_a_pass_backdrop_is_remembered_for_the_layer_below_not_focused
    app = FieldsApp.new
    harness(app) do |h|
      x = KeyField.new(:x, app.log)
      overlay = PassOverlay.new(x)
      app.summon(overlay)
      app.log.clear

      h.mouse(action: :press, button: :left, x: 2, y: 1)
      h.mouse(action: :release, button: :left, x: 2, y: 1)

      assert_same x, h.focused
      assert_empty app.log

      h.type("q")

      assert_equal [[:key, :x, "q"]], app.log
      app.log.clear

      overlay.dismiss

      assert_equal [%i[blur x], %i[unmount x], %i[focus b]], app.log
      assert_same app.b, h.focused
    end
  end

  # A Button whose disabled flag can change after it is built.
  class SwitchButton < Thaum::Button
    attr_writer :disabled
  end

  # The given Sigils on rows 0, 1, ...; logs the keys that reach its root.
  class KeyListOverlay < ListOverlay
    attr_reader :keys
    attr_writer :items

    def initialize(*)
      super
      @keys = []
    end

    def on_key(event) = @keys << event.key
  end

  def test_an_overlay_that_opened_without_the_keyboard_does_not_take_it_when_a_button_is_enabled
    app = FieldsApp.new
    harness(app) do |h|
      ok = SwitchButton.new(label: "ok", disabled: true)
      overlay = KeyListOverlay.new(ok)
      app.summon(overlay)
      ok.disabled = false
      overlay.repartition
      app.log.clear

      assert_same app.a, h.focused
      refute_predicate ok, :in_keyboard_layer?

      h.key(:tab)

      assert_same app.b, h.focused

      h.key(:tab)

      assert_same app.a, h.focused
      assert_empty overlay.keys
    end
  end

  def test_an_overlay_that_took_the_keyboard_keeps_it_with_nothing_focusable_left
    app = FieldsApp.new
    harness(app) do |h|
      ok = SwitchButton.new(label: "ok")
      cancel = SwitchButton.new(label: "cancel")
      overlay = KeyListOverlay.new(ok, cancel)
      app.summon(overlay)
      app.log.clear
      cancel.disabled = true
      overlay.items = [cancel]
      overlay.repartition

      assert_nil h.focused
      assert_predicate cancel, :in_keyboard_layer?

      h.key(:tab)
      h.type("q")

      assert_nil h.focused
      assert_equal [:tab, "q"], overlay.keys
      assert_empty app.log
    end
  end

  def test_a_sigil_covered_in_an_overlay_that_ends_under_another_is_unmounted_without_a_second_blur
    app = FieldsApp.new
    harness(app) do |h|
      x = KeyField.new(:x, app.log)
      y = Field.new(:y, app.log)
      lower = ListOverlay.new(x)
      upper = ListOverlay.new(y)
      app.summon(lower)
      app.log.clear
      app.summon(upper)

      assert_equal [%i[blur x], %i[focus y]], app.log
      app.log.clear

      lower.dismiss

      assert_equal [upper], app.thaum_overlays
      assert_equal [%i[unmount x]], app.log
      assert_same y, h.focused
    end
  end
end
