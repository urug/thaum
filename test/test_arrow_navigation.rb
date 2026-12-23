# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Focus groups (Panels by default) move focus with the arrow keys, following
# their partition, and pass an arrow on when they can't move that way.
# move_focus lets an app remap the movement. Driven end to end through the
# Harness on a small replica of examples/theme_picker.rb.
class TestArrowNavigation < Minitest::Test
  # name, notify, beta and plan stacked, with save and cancel side by side
  # beneath them.
  class Form
    include Thaum::Octagram

    attr_reader :name, :notify, :beta, :plan, :save, :cancel

    def initialize
      @name   = Thaum::TextInput.new(placeholder: "Your name")
      @notify = Thaum::Checkbox.new(label: "Email me")
      @beta   = Thaum::Checkbox.new(label: "Join the beta")
      @plan   = Thaum::RadioGroup.new(items: %w[Free Pro Team], chosen: 1)
      @save   = Thaum::Button.new(label: "Save")
      @cancel = Thaum::Button.new(label: "Cancel")
    end

    def partition
      vertical do
        region(height: 1) { @name }
        region(height: 1) { @notify }
        region(height: 1) { @beta }
        region(height: 3) { @plan }
        region(height: 1) do
          horizontal do
            region(width: 10) { @save }
            region(width: 12) { @cancel }
          end
        end
      end
    end
  end

  # The Themes Panel beside the Account and Activity Panels; ←/→ that
  # reach the App switch pages.
  class Picker
    include Thaum::App

    key_mapping left: :prev_page, right: :next_page, "j" => :down_please

    attr_reader :list, :form, :refresh, :account, :activity, :themes, :pages, :moved

    def initialize(account_class: Thaum::Panel)
      @list = Thaum::Select.new(items: %w[dark light dusk])
      @form = Form.new
      @refresh = Thaum::Button.new(label: "Refresh")
      @themes = Thaum::Panel.new(child: @list, title: "Themes")
      @account = account_class.new(child: @form, title: "Account")
      @activity = Thaum::Panel.new(child: @refresh, title: "Activity")
      @pages = 0
    end

    def partition
      horizontal do
        region(width: 12) { @themes }
        region(width: 24) { @account }
        region(width: :fill) { @activity }
      end
    end

    def prev_page = @pages -= 1
    def next_page = @pages += 1
    def down_please = (@moved = move_focus(:down))
  end

  def run_picker(app = Picker.new, &)
    Thaum::Test::Harness.run(app, cols: 80, rows: 14, &)
  end

  def test_down_walks_the_account_form_and_through_the_radio_group
    app = Picker.new
    form = app.form
    run_picker(app) do |h|
      app.focus(form.name)
      h.key(:down)
      h.key(:down)
      h.key(:down)

      assert_same form.plan, h.focused
      h.key(:down)

      assert_same form.plan, h.focused, "↓ moves the RadioGroup cursor to Team first"
      h.key(:down)

      assert_same form.save, h.focused
    end
  end

  def test_down_steps_through_the_account_form
    app = Picker.new
    form = app.form
    run_picker(app) do |h|
      app.focus(form.name)
      h.key(:down)

      assert_same form.notify, h.focused
      h.key(:down)

      assert_same form.beta, h.focused
      h.key(:up)

      assert_same form.notify, h.focused
    end
  end

  def test_left_right_move_between_save_and_cancel
    app = Picker.new
    form = app.form
    run_picker(app) do |h|
      app.focus(form.save)
      h.key(:right)

      assert_same form.cancel, h.focused
      h.key(:left)

      assert_same form.save, h.focused
      assert_equal 0, app.pages, "an arrow that moved focus does not reach the App"
    end
  end

  def test_an_arrow_with_nowhere_to_go_reaches_the_app_mapping
    app = Picker.new
    run_picker(app) do |h|
      app.focus(app.list)
      h.key(:left)

      assert_same app.list, h.focused
      assert_equal(-1, app.pages)

      app.focus(app.form.cancel)
      h.key(:right)

      assert_same app.form.cancel, h.focused, "the group does not move focus out of itself"
      assert_equal 0, app.pages
    end
  end

  def test_modified_arrows_never_move_focus
    app = Picker.new
    form = app.form
    run_picker(app) do |h|
      app.focus(form.notify)
      h.key(:down, shift: true)
      h.key(:down, ctrl: true)
      h.key(:down, alt: true)

      assert_same form.notify, h.focused
      app.focus(form.save)
      h.key(:right, shift: true)

      assert_same form.save, h.focused
      assert_equal 0, app.pages, "the App maps plain ←/→ only"
    end
  end

  class CustomPanel < Thaum::Panel
    key_mapping down: :custom

    attr_reader :customs

    def custom = (@customs = (@customs || 0) + 1)
  end

  def test_a_group_class_mapping_an_arrow_takes_it
    app = Picker.new(account_class: CustomPanel)
    form = app.form
    run_picker(app) do |h|
      app.focus(form.notify)
      h.key(:down)

      assert_same form.notify, h.focused
      assert_equal 1, app.account.customs
      h.key(:up)

      assert_same form.name, h.focused, "an arrow the class doesn't map still moves focus"
    end
  end

  # Handles "x" itself and hands every other key to super, as the Octagram
  # docs ask of a group that overrides on_key.
  class XPanel < Thaum::Panel
    attr_reader :xs

    def on_key(event)
      return (@xs = (@xs || 0) + 1) if event.key == "x"

      super
    end
  end

  def test_a_group_overriding_on_key_and_calling_super_still_moves_focus
    app = Picker.new(account_class: XPanel)
    form = app.form
    run_picker(app) do |h|
      app.focus(form.notify)
      h.type("x")

      assert_equal 1, app.account.xs
      h.key(:down)

      assert_same form.beta, h.focused
    end
  end

  # a and b in an inner Panel, c below it, all in an outer Panel.
  class Nested
    include Thaum::App

    key_mapping "j" => :down_please

    attr_reader :a, :b, :c, :inner, :outer, :column, :moved

    def initialize(outer_class: Thaum::Panel)
      @a, @b, @c = %w[a b c].map { |label| Thaum::Button.new(label:) }
      @column = Column.new(@a, @b)
      @inner = Thaum::Panel.new(child: @column)
      @outer = outer_class.new(child: Column.new(@inner, @c))
    end

    def partition = vertical { region(height: :fill) { @outer } }
    def down_please = (@moved = move_focus(:down))
  end

  class Column
    include Thaum::Octagram

    def initialize(*items) = (@items = items)

    def partition
      items = @items
      vertical { items.each { |item| region(height: item.is_a?(Thaum::Panel) ? 4 : 1) { item } } }
    end
  end

  def test_nested_group_bubbles_at_its_edge_to_the_outer_group
    app = Nested.new
    Thaum::Test::Harness.run(app, cols: 20, rows: 10) do |h|
      app.focus(app.a)
      h.key(:down)

      assert_same app.b, h.focused
      h.key(:down)

      assert_same app.c, h.focused
      h.key(:up)

      assert_same app.b, h.focused
    end
  end

  # The outer order reverses the inner group's Sigils: an arrow at the inner
  # group's edge must still leave it, not bounce back into it.
  class ReorderedOuter < Thaum::Panel
    attr_writer :order

    def focus_order = @order
  end

  def test_an_outer_focus_order_moves_past_a_nested_group_as_one_unit
    app = Nested.new(outer_class: ReorderedOuter)
    app.outer.order = [app.b, app.a, app.c]
    Thaum::Test::Harness.run(app, cols: 20, rows: 10) do |h|
      app.focus(app.a)
      h.key(:down)

      assert_same app.b, h.focused
      h.key(:down)

      assert_same app.c, h.focused
      h.key(:up)

      assert_same app.b, h.focused
      h.key(:up)

      assert_same app.a, h.focused
    end
  end

  class CustomOuter < Thaum::Panel
    key_mapping down: :custom

    attr_reader :customs

    def custom = (@customs = (@customs || 0) + 1)
  end

  # The inner group steps within itself only, and emits at its edge, so the
  # outer group's own mapping sees the arrow before any movement there.
  def test_an_arrow_the_inner_group_cannot_use_reaches_the_outer_groups_mapping
    app = Nested.new(outer_class: CustomOuter)
    Thaum::Test::Harness.run(app, cols: 20, rows: 10) do |h|
      app.focus(app.a)
      h.key(:down)

      assert_same app.b, h.focused
      assert_nil app.outer.customs
      h.key(:down)

      assert_same app.b, h.focused
      assert_equal 1, app.outer.customs
    end
  end

  def test_move_focus_from_the_app_crosses_nested_groups
    app = Nested.new
    Thaum::Test::Harness.run(app, cols: 20, rows: 10) do |h|
      app.focus(app.a)
      h.type("j")

      assert_same app.b, h.focused
      assert app.moved
      h.type("j")

      assert_same app.c, h.focused
      assert app.moved
      h.type("j")

      assert_same app.c, h.focused
      refute app.moved
    end
  end

  def test_an_octagrams_move_focus_bubbles_outward_and_reports_whether_it_moved
    app = Nested.new
    Thaum::Test::Harness.run(app, cols: 20, rows: 10) do |h|
      app.focus(app.b)

      assert app.inner.move_focus(:down)
      assert_same app.c, h.focused
      refute app.outer.move_focus(:down)
      assert_same app.c, h.focused
      assert app.outer.move_focus(:up)
      assert_same app.b, h.focused
    end
  end

  def test_move_focus_on_a_plain_octagram_starts_at_its_nearest_enclosing_group
    app = Nested.new
    column = app.column
    Thaum::Test::Harness.run(app, cols: 20, rows: 10) do |h|
      app.focus(app.a)

      refute_predicate column, :focus_group?
      assert column.move_focus(:down)
      assert_same app.b, h.focused
    end
  end

  def test_an_octagrams_move_focus_does_nothing_when_the_focus_is_outside_it
    app = Nested.new
    Thaum::Test::Harness.run(app, cols: 20, rows: 10) do |h|
      app.focus(app.c)

      refute app.inner.move_focus(:up)
      assert_same app.c, h.focused
    end
  end

  def test_move_focus_with_nothing_focused_returns_false
    app = Nested.new
    Thaum::Test::Harness.run(app, cols: 20, rows: 10) do |h|
      app.focus(nil)

      assert_nil h.focused
      refute app.move_focus(:down)
    end
  end

  def test_move_focus_rejects_an_unknown_direction
    app = Nested.new
    Thaum::Test::Harness.run(app, cols: 20, rows: 10) do
      app.focus(app.a)

      assert_raises(ArgumentError) { app.move_focus(:sideways) }
      assert_raises(ArgumentError) { app.inner.move_focus(:sideways) }
      app.focus(nil)

      assert_raises(ArgumentError) { app.move_focus(:sideways) }
      assert_raises(ArgumentError) { app.outer.move_focus("down") }
    end
  end

  def test_arrow_movement_updates_the_groups_memory
    app = Picker.new
    form = app.form
    run_picker(app) do |h|
      app.focus(form.name)
      h.key(:down)
      h.key(:down)

      assert_same form.beta, h.focused
      h.key(:tab)

      assert_same app.refresh, h.focused
      h.key(:tab, shift: true)

      assert_same form.beta, h.focused
    end
  end

  # An outer group's move_focus walks the groups nested in it as if they
  # were plain Octagrams, so it moves inside the nested one when it can.
  def test_an_outer_groups_move_focus_moves_inside_a_nested_group
    app = Nested.new
    Thaum::Test::Harness.run(app, cols: 20, rows: 10) do |h|
      app.focus(app.a)

      assert app.outer.move_focus(:down)
      assert_same app.b, h.focused
    end
  end

  # An Overlay that emits keys passes an arrow to its opener chain. The
  # Panel around the opener must not move focus across layers: the arrow
  # reaches the App's `down:` mapping.
  class PassingOverlay
    include Thaum::Overlay

    def initialize(*items) = (@items = items)
    def on_key(event) = event.key == :escape ? super : emit(event)

    def partition
      items = @items
      centered(width: 10, height: 4) { Thaum::Panel.new(child: Column.new(*items)) }
    end
  end

  class OverlayHost
    include Thaum::App

    key_mapping down: :hit

    attr_reader :p1, :p2, :yes, :no, :hits, :panel

    def initialize
      @p1, @p2, @yes, @no = %w[p1 p2 yes no].map { |label| Thaum::Button.new(label:) }
      @hits  = 0
      @panel = Thaum::Panel.new(child: Column.new(@p1, @p2))
    end

    def hit = @hits += 1

    def partition
      panel = @panel
      vertical { region(height: :fill) { panel } }
    end
  end

  # An Overlay mapping j to its own move_focus walks the Panel inside it.
  class RemapOverlay
    include Thaum::Overlay

    key_mapping "j" => :focus_down

    attr_reader :moved

    def initialize(*items) = (@items = items)
    def focus_down = (@moved = move_focus(:down))

    def partition
      items = @items
      centered(width: 10, height: 4) { Thaum::Panel.new(child: Column.new(*items)) }
    end
  end

  def test_an_overlays_move_focus_moves_inside_the_panel_it_holds
    app = OverlayHost.new
    Thaum::Test::Harness.run(app, cols: 30, rows: 12) do |h|
      app.focus(app.p1)
      overlay = RemapOverlay.new(app.yes, app.no)
      app.p1.summon(overlay)

      assert_same app.yes, h.focused
      h.key("j")

      assert_same app.no, h.focused
      assert overlay.moved
    end
  end

  def test_an_arrow_passed_from_an_overlay_through_a_panel_reaches_the_app_mapping
    app = OverlayHost.new
    Thaum::Test::Harness.run(app, cols: 30, rows: 12) do |h|
      app.focus(app.p1)
      app.p1.summon(PassingOverlay.new(app.yes, app.no))

      assert_same app.yes, h.focused
      h.key(:down)

      assert_same app.no, h.focused
      assert_equal 0, app.hits
      h.key(:down)

      assert_same app.no, h.focused
      assert_equal 1, app.hits
      assert_same app.p1, app.panel.thaum_remembered_focus
    end
  end
end
