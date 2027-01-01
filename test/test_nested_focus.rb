# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require_relative "codex/codex_fixtures"

# A focus change asked for from inside a focus hook (on_focus or on_blur)
# waits until every hook of the change in progress has run, then runs as a
# change of its own. The last change asked for wins, and on_focus and
# on_blur still alternate: no Sigil gets on_blur without an on_focus
# before it, or on_focus while another Sigil holds focus.
class TestNestedFocus < Minitest::Test
  # A focusable Sigil that logs its focus hooks as [hook, name] and runs
  # the given lambda, if any, from each.
  class Field
    include Thaum::Sigil

    attr_reader :name
    attr_accessor :on_blur_hook, :on_focus_hook

    def initialize(name, log)
      @name = name
      @log  = log
    end

    def inspect = "#<Field #{@name}>"

    def on_focus
      @log << [:focus, @name]
      on_focus_hook&.call
    end

    def on_blur
      @log << [:blur, @name]
      on_blur_hook&.call
    end

    def render(canvas:, theme:); end
  end

  # Fields a, b, c, d on rows 0-3; a is focused first.
  class FieldsApp
    include Thaum::App

    attr_reader :log, :a, :b, :c, :d

    def initialize
      @log = []
      @a, @b, @c, @d = %i[a b c d].map { |name| Field.new(name, @log) }
    end

    def partition
      fields = [@a, @b, @c, @d]
      vertical do
        fields.each { |field| region(height: 1) { field } }
        region(height: :fill) { nil }
      end
    end
  end

  # FieldsApp that leaves b out of its partition once hide_b is set.
  class HidingApp < FieldsApp
    attr_accessor :hide_b

    def partition
      fields = [@a, @hide_b ? nil : @b, @c, @d]
      vertical do
        fields.each { |field| region(height: 1) { field } }
        region(height: :fill) { nil }
      end
    end
  end

  # FieldsApp with a Field e below d once show_e is set.
  class GrowingApp < FieldsApp
    attr_reader :e
    attr_accessor :show_e

    def initialize
      super
      @e = Field.new(:e, @log)
    end

    def partition
      fields = [@a, @b, @c, @d, @show_e ? @e : nil]
      vertical do
        fields.each { |field| region(height: 1) { field } }
        region(height: :fill) { nil }
      end
    end
  end

  # HidingApp with a Field e below d once show_e is set.
  class HidingGrowingApp < HidingApp
    attr_reader :e
    attr_accessor :show_e

    def initialize
      super
      @e = Field.new(:e, @log)
    end

    def partition
      fields = [@a, @hide_b ? nil : @b, @c, @d, @show_e ? @e : nil]
      vertical do
        fields.each { |field| region(height: 1) { field } }
        region(height: :fill) { nil }
      end
    end
  end

  # Stacks its items, a Panel four rows high and a Sigil one.
  class Column
    include Thaum::Octagram

    def initialize(*items) = @items = items

    def partition
      items = @items
      vertical { items.each { |item| region(height: item.is_a?(Thaum::Panel) ? 4 : 1) { item } } }
    end
  end

  # a on top; below it p and q in an inner Panel, with r under that, all in
  # an outer Panel.
  class GroupsApp
    include Thaum::App

    attr_reader :log, :a, :p, :q, :r

    def initialize
      @log = []
      @a, @p, @q, @r = %i[a p q r].map { |name| Field.new(name, @log) }
      @outer = Thaum::Panel.new(child: Column.new(Thaum::Panel.new(child: Column.new(@p, @q)), @r))
    end

    def partition
      a = @a
      outer = @outer
      vertical do
        region(height: 1) { a }
        region(height: :fill) { outer }
      end
    end
  end

  # Field a above a Book; on_turned records the page shown when it runs.
  class BookApp
    include Thaum::App

    attr_reader :log, :a, :codex

    def initialize
      @log = []
      @a = Field.new(:a, @log)
      @codex = CodexFixtures::Book.new
      log = @log
      codex = @codex
      @codex.define_singleton_method(:on_turned) { |to:, **| log << [:turned, to, codex.send(:shown_page_name)] }
    end

    def partition
      a = @a
      codex = @codex
      vertical do
        region(height: 1) { a }
        region(height: :fill) { codex }
      end
    end

    def on_event(_event); end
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

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 20, rows: 6, &)

  def test_a_focus_from_on_blur_waits_until_the_change_in_progress_has_focused
    app = FieldsApp.new
    harness(app) do |h|
      app.a.on_blur_hook = -> { app.focus(app.c) }
      app.log.clear
      app.focus(app.b)

      assert_equal [%i[blur a], %i[focus b], %i[blur b], %i[focus c]], app.log
      assert_same app.c, h.focused
    end
  end

  def test_a_focus_from_on_focus_runs_after_that_on_focus_returns
    app = FieldsApp.new
    harness(app) do |h|
      app.b.on_focus_hook = lambda {
        app.focus(app.c)
        app.log << %i[on_focus_returns b]
      }
      app.log.clear
      app.focus(app.b)

      assert_equal [%i[blur a], %i[focus b], %i[on_focus_returns b], %i[blur b], %i[focus c]], app.log
      assert_same app.c, h.focused
    end
  end

  def test_the_last_focus_asked_for_from_a_hook_wins
    app = FieldsApp.new
    harness(app) do |h|
      app.a.on_blur_hook = lambda {
        app.focus(app.c)
        app.focus(app.d)
      }
      app.log.clear
      app.focus(app.b)

      assert_equal [%i[blur a], %i[focus b], %i[blur b], %i[focus d]], app.log
      assert_same app.d, h.focused
    end
  end

  def test_asking_again_for_the_sigil_being_focused_replaces_an_earlier_request
    app = FieldsApp.new
    harness(app) do |h|
      app.a.on_blur_hook = lambda {
        app.focus(app.c)
        app.focus(app.b)
      }
      app.log.clear
      app.focus(app.b)

      assert_equal [%i[blur a], %i[focus b]], app.log
      assert_same app.b, h.focused
    end
  end

  def test_a_focus_of_nil_from_a_hook_waits_and_then_blurs
    app = FieldsApp.new
    harness(app) do |h|
      app.a.on_blur_hook = -> { app.focus(nil) }
      app.log.clear
      app.focus(app.b)

      assert_equal [%i[blur a], %i[focus b], %i[blur b]], app.log
      assert_nil h.focused
    end
  end

  # Each queued change is a change of its own, so its hooks can ask again.
  def test_a_focus_asked_for_by_a_waiting_changes_hook_runs_after_it
    app = FieldsApp.new
    harness(app) do |h|
      app.a.on_blur_hook = -> { app.focus(app.c) }
      app.b.on_blur_hook = -> { app.focus(app.d) }
      app.log.clear
      app.focus(app.b)

      assert_equal [%i[blur a], %i[focus b], %i[blur b], %i[focus c], %i[blur c], %i[focus d]], app.log
      assert_same app.d, h.focused
    end
  end

  def test_a_raising_hook_still_runs_the_focus_it_asked_for_and_leaves_focus_free
    app = FieldsApp.new
    harness(app) do |h|
      app.a.on_blur_hook = lambda {
        app.focus(app.c)
        raise "boom in on_blur"
      }
      app.log.clear
      err = capture_io { app.focus(app.b) }.last

      assert_match(/unhandled exception in .*Field#on_blur: RuntimeError: boom in on_blur/, err)
      assert_equal [%i[blur a], %i[focus b], %i[blur b], %i[focus c]], app.log
      assert_same app.c, h.focused

      app.log.clear
      app.focus(app.d)

      assert_equal [%i[blur c], %i[focus d]], app.log
      assert_same app.d, h.focused
    end
  end

  def test_a_raising_waiting_change_does_not_leave_focus_in_progress
    app = FieldsApp.new
    harness(app) do |h|
      app.a.on_blur_hook = -> { app.focus(app.c) }
      app.c.on_focus_hook = -> { raise "boom in on_focus" }
      app.log.clear
      err = capture_io { app.focus(app.b) }.last

      assert_match(/unhandled exception in .*Field#on_focus: RuntimeError: boom in on_focus/, err)
      assert_same app.c, h.focused

      app.log.clear
      app.focus(app.d)

      assert_equal [%i[blur c], %i[focus d]], app.log
      assert_same app.d, h.focused
    end
  end

  # safe_invoke lets a MissingMappedMethodError out of a hook. The focus
  # that hook asked for goes with it, rather than waiting to take over the
  # next, unrelated focus change.
  def test_a_hook_error_that_escapes_drops_the_focus_it_asked_for
    app = FieldsApp.new
    harness(app) do |h|
      app.a.on_blur_hook = lambda {
        app.focus(app.c)
        raise Thaum::MissingMappedMethodError, "no such method"
      }
      assert_raises(Thaum::MissingMappedMethodError) { app.focus(app.b) }
      app.a.on_blur_hook = nil
      app.log.clear
      app.focus(app.d)

      assert_equal [%i[blur b], %i[focus d]], app.log
      assert_same app.d, h.focused
    end
  end

  # A Sigil in a layer that does not hold the keyboard is only remembered
  # for its layer, at once, as a focus from outside a hook is.
  def test_a_focus_from_a_hook_into_a_covered_layer_is_remembered_for_that_layer
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      y = Field.new(:y, app.log)
      overlay = ListOverlay.new(x, y)
      app.summon(overlay)
      x.on_blur_hook = -> { app.focus(app.c) }
      app.log.clear
      h.key(:tab)

      assert_equal [%i[blur x], %i[focus y]], app.log
      assert_same y, h.focused

      app.log.clear
      overlay.finish

      assert_equal [%i[blur y], %i[focus c]], app.log
      assert_same app.c, h.focused
    end
  end

  def test_a_summon_from_on_blur_waits_until_the_change_in_progress_has_focused
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      app.a.on_blur_hook = -> { app.summon(ListOverlay.new(x)) }
      app.log.clear
      app.focus(app.b)

      assert_equal [%i[blur a], %i[focus b], %i[blur b], %i[focus x]], app.log
      assert_same x, h.focused
    end
  end

  def test_ending_an_overlay_from_on_blur_waits_until_the_change_in_progress_has_focused
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      y = Field.new(:y, app.log)
      overlay = ListOverlay.new(x, y)
      app.summon(overlay)
      x.on_blur_hook = -> { overlay.finish }
      app.log.clear
      h.key(:tab)

      assert_equal [%i[blur x], %i[focus y], %i[blur y], %i[focus a]], app.log
      assert_same app.a, h.focused
    end
  end

  # The repartition waits its turn, then repairs focus as any pass does:
  # b is blurred before it leaves, and focus goes to its successor.
  def test_a_repartition_from_on_blur_waits_until_the_change_in_progress_has_focused
    app = HidingApp.new
    harness(app) do |h|
      app.a.on_blur_hook = lambda {
        app.hide_b = true
        app.repartition
      }
      app.log.clear
      app.focus(app.b)

      assert_equal [%i[blur a], %i[focus b], %i[blur b], %i[focus c]], app.log
      assert_same app.c, h.focused
      assert_nil app.b.thaum_root
    end
  end

  def test_a_repartition_from_on_focus_runs_after_that_on_focus_returns
    app = HidingApp.new
    harness(app) do |h|
      app.b.on_focus_hook = lambda {
        app.hide_b = true
        app.repartition
        app.log << %i[on_focus_returns b]
      }
      app.log.clear
      app.focus(app.b)

      assert_equal [%i[blur a], %i[focus b], %i[on_focus_returns b], %i[blur b], %i[focus c]], app.log
      assert_same app.c, h.focused
    end
  end

  def test_a_focus_from_a_hook_on_a_sigil_its_repartition_adds_lands
    app = GrowingApp.new
    harness(app) do |h|
      app.a.on_blur_hook = lambda {
        app.show_e = true
        app.repartition
        app.focus(app.e)
      }
      app.log.clear
      app.focus(app.b)

      assert_equal [%i[blur a], %i[focus b], %i[blur b], %i[focus e]], app.log
      assert_same app.e, h.focused
    end
  end

  def test_a_focus_from_a_hook_on_a_sigil_of_the_overlay_it_summons_lands
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      y = Field.new(:y, app.log)
      app.a.on_blur_hook = lambda {
        app.summon(ListOverlay.new(x, y))
        app.focus(y)
      }
      app.log.clear
      app.focus(app.b)

      assert_equal [%i[blur a], %i[focus b], %i[blur b], %i[focus x], %i[blur x], %i[focus y]], app.log
      assert_same y, h.focused
    end
  end

  # A focus asked for after the summon runs after it, whether or not the
  # hook also repartitioned: the overlay covers b, and c is remembered for
  # the App's layer.
  def test_a_summon_runs_before_the_focus_a_hook_asked_for_after_it
    [false, true].each do |also_repartition|
      app = FieldsApp.new
      harness(app) do |h|
        x = Field.new(:x, app.log)
        overlay = ListOverlay.new(x)
        app.a.on_blur_hook = lambda {
          app.repartition if also_repartition
          app.summon(overlay)
          app.focus(app.c)
        }
        app.log.clear
        app.focus(app.b)

        assert_equal [%i[blur a], %i[focus b], %i[blur b], %i[focus x]], app.log, "repartition: #{also_repartition}"
        app.log.clear
        overlay.finish

        assert_equal [%i[blur x], %i[focus c]], app.log
        assert_same app.c, h.focused
      end
    end
  end

  # A focus asked for before the summon runs before it, so it can't undo
  # the overlay's initial focus, whether or not the hook also repartitioned.
  def test_a_focus_asked_for_before_a_summon_runs_before_it
    [false, true].each do |also_repartition|
      app = FieldsApp.new
      harness(app) do |h|
        x = Field.new(:x, app.log)
        app.a.on_blur_hook = lambda {
          app.focus(nil)
          app.repartition if also_repartition
          app.summon(ListOverlay.new(x))
        }
        app.log.clear
        app.focus(app.b)

        assert_equal [%i[blur a], %i[focus b], %i[blur b], %i[focus x]], app.log, "repartition: #{also_repartition}"
        assert_same x, h.focused
      end
    end
  end

  # Asked for between two summons, the focus runs between them: it blurs
  # the first overlay's x, and the second overlay's initial focus stands.
  def test_a_focus_asked_for_between_two_summons_runs_between_them
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      y = Field.new(:y, app.log)
      app.a.on_blur_hook = lambda {
        app.summon(ListOverlay.new(x))
        app.focus(nil)
        app.summon(ListOverlay.new(y))
      }
      app.log.clear
      app.focus(app.b)

      assert_equal [%i[blur a], %i[focus b], %i[blur b], %i[focus x], %i[blur x], %i[focus y]], app.log
      assert_same y, h.focused
    end
  end

  # Focus repair focuses c, whose on_focus adds e and focuses it: the focus
  # waits behind that repartition, which runs once the pass that repaired
  # focus has, and lands as it does outside a pass.
  def test_a_focus_from_focus_repair_on_a_sigil_its_repartition_adds_lands
    app = HidingGrowingApp.new
    harness(app) do |h|
      app.focus(app.b)
      app.c.on_focus_hook = lambda {
        app.c.on_focus_hook = nil
        app.show_e = true
        app.repartition
        app.focus(app.e)
      }
      app.log.clear
      app.hide_b = true
      app.repartition

      assert_equal [%i[blur b], %i[focus c], %i[blur c], %i[focus e]], app.log
      assert_same app.e, h.focused
    end
  end

  # The pass that parked the focus raises after focus repair (its App's
  # focus_order still names b): the repartition the hook asked for is
  # dropped, and the focus that waited behind it goes with it, so a later,
  # unrelated pass that mounts e doesn't focus it.
  def test_a_focus_waiting_behind_a_pass_that_raises_is_dropped_with_it
    app = HidingGrowingApp.new
    order = %i[a b c d]
    app.define_singleton_method(:focus_order) { order.map { |name| instance_variable_get(:"@#{name}") } }
    harness(app) do |h|
      app.focus(app.b)
      app.c.on_focus_hook = lambda {
        app.c.on_focus_hook = nil
        app.show_e = true
        app.repartition
        app.focus(app.e)
      }
      app.hide_b = true
      assert_raises(Thaum::FocusOrderError) { app.repartition }
      assert_same app.c, h.focused

      order.replace(%i[a c d e])
      app.repartition

      assert_same app.c, h.focused
    end
  end

  # Focus repair focuses c, whose on_focus summons and then focuses d: the
  # summon waits for the pass, and the focus waits behind it, so d is
  # remembered for the covered App layer rather than focused first.
  def test_a_summon_from_focus_repair_runs_before_the_focus_asked_for_after_it
    app = HidingApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      overlay = ListOverlay.new(x)
      app.focus(app.b)
      app.c.on_focus_hook = lambda {
        app.c.on_focus_hook = nil
        app.summon(overlay)
        app.focus(app.d)
      }
      app.log.clear
      app.hide_b = true
      app.repartition

      assert_equal [%i[blur b], %i[focus c], %i[blur c], %i[focus x]], app.log
      app.log.clear
      overlay.finish

      assert_equal [%i[blur x], %i[focus d]], app.log
      assert_same app.d, h.focused
    end
  end

  # The on_blur that a repartition removal runs holds nothing back: its
  # focus runs at once, and focus repair, which would pick c, leaves it.
  def test_a_focus_from_a_removed_sigils_on_blur_wins_over_focus_repair
    app = HidingApp.new
    harness(app) do |h|
      app.focus(app.b)
      app.b.on_blur_hook = -> { app.focus(app.d) }
      app.log.clear
      app.hide_b = true
      app.repartition

      assert_equal [%i[blur b], %i[focus d]], app.log
      assert_same app.d, h.focused
    end
  end

  # The last request wins even when it asks for nothing.
  def test_a_focus_of_nil_from_a_removed_sigils_on_blur_leaves_nothing_focused
    app = HidingApp.new
    harness(app) do |h|
      app.focus(app.b)
      app.b.on_blur_hook = -> { app.focus(nil) }
      app.log.clear
      app.hide_b = true
      app.repartition

      assert_equal [%i[blur b]], app.log
      assert_nil h.focused
    end
  end

  # Only a focus that lands in the keyboard layer stands over focus repair:
  # one on e, which the same pass adds but hasn't mounted yet, is dropped,
  # and repair picks c as if nothing was asked.
  def test_a_dropped_focus_from_a_removed_sigils_on_blur_leaves_focus_repair_to_pick
    app = HidingGrowingApp.new
    harness(app) do |h|
      app.focus(app.b)
      app.b.on_blur_hook = -> { app.focus(app.e) }
      app.log.clear
      app.hide_b = true
      app.show_e = true
      app.repartition

      assert_equal [%i[blur b], %i[focus c]], app.log
      assert_same app.c, h.focused
    end
  end

  # A focus into a covered layer is only remembered there, so the keyboard
  # layer's repair still runs: y is focused, and c once the overlay ends.
  def test_a_covered_layer_focus_from_a_removed_sigils_on_blur_leaves_focus_repair_to_pick
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      y = Field.new(:y, app.log)
      items = [x, y]
      overlay = ListOverlay.new
      overlay.define_singleton_method(:partition) do
        list = items
        vertical do
          list.each { |item| region(height: 1) { item } }
          region(height: :fill) { nil }
        end
      end
      app.summon(overlay)
      x.on_blur_hook = -> { app.focus(app.c) }
      app.log.clear
      items.delete(x)
      overlay.repartition

      assert_equal [%i[blur x], %i[focus y]], app.log
      assert_same y, h.focused
      app.log.clear
      overlay.finish

      assert_equal [%i[blur y], %i[focus c]], app.log
      assert_same app.c, h.focused
    end
  end

  # A waiting repartition removes b, and the on_focus of c, which focus
  # repair picks, asks for a: that request is later than the d the first
  # hook asked for, replaces it, and wins.
  def test_a_focus_from_a_waiting_repartitions_repair_replaces_the_focus_waiting_before_it
    app = HidingApp.new
    harness(app) do |h|
      app.a.on_blur_hook = lambda {
        app.a.on_blur_hook = nil
        app.hide_b = true
        app.repartition
        app.focus(app.d)
      }
      app.c.on_focus_hook = lambda {
        app.c.on_focus_hook = nil
        app.focus(app.a)
      }
      app.log.clear
      app.focus(app.b)

      assert_equal [%i[blur a], %i[focus b], %i[blur b], %i[focus c], %i[blur c], %i[focus a]], app.log
      assert_same app.a, h.focused
    end
  end

  # Focus repair's c asks for a summon, a repartition adding e, then d, so
  # d is parked behind the pass. The queued pass mounts e, whose on_mount
  # asks for a: that is later than d and replaces it, so once the overlay
  # ends a is focused again, not d.
  def test_a_focus_asked_for_after_a_parked_focus_replaces_it
    app = HidingGrowingApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      overlay = ListOverlay.new(x)
      app.e.define_singleton_method(:on_mount) { app.focus(app.a) }
      app.focus(app.b)
      app.c.on_focus_hook = lambda {
        app.c.on_focus_hook = nil
        app.summon(overlay)
        app.show_e = true
        app.repartition
        app.focus(app.d)
      }
      app.hide_b = true
      app.repartition
      app.log.clear
      overlay.finish

      assert_equal [%i[blur x], %i[focus a]], app.log
      assert_same app.a, h.focused
    end
  end

  # The hook asks for a repartition that removes b, then d, then a summon.
  # Focus repair, run from the waiting repartition, runs a focus change of
  # its own; the summon still waits for d, so d is remembered under the
  # overlay and focused once it ends.
  def test_a_summon_asked_for_after_a_focus_waits_for_it_across_a_waiting_repartitions_repair
    app = HidingApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      overlay = ListOverlay.new(x)
      app.a.on_blur_hook = lambda {
        app.a.on_blur_hook = nil
        app.hide_b = true
        app.repartition
        app.focus(app.d)
        app.summon(overlay)
      }
      app.log.clear
      app.focus(app.b)

      assert_equal [%i[blur a], %i[focus b], %i[blur b], %i[focus c], %i[blur c], %i[focus d], %i[blur d], %i[focus x]],
                   app.log
      app.log.clear
      overlay.finish

      assert_equal [%i[blur x], %i[focus d]], app.log
      assert_same app.d, h.focused
    end
  end

  # An overlay that leaves the keyboard where it is.
  class SideOverlay < ListOverlay
    def takes_keyboard? = false
  end

  # The hook asks for the side overlay's dismiss, then focus(nil), then the
  # summon of s. The dismiss handler focuses c, whose on_focus asks for the
  # summon of t and then d: those run after s, in the order asked, so t's
  # y is focused at the end, not cleared by the earlier focus(nil).
  def test_a_focus_asked_for_while_the_stack_runs_up_to_an_earlier_focus_waits_for_it
    app = FieldsApp.new
    harness(app) do |h|
      side = SideOverlay.new(Field.new(:w, app.log))
      s = ListOverlay.new(Field.new(:x, app.log))
      y = Field.new(:y, app.log)
      t = ListOverlay.new(y)
      app.summon(side) { |on| on.dismiss { app.focus(app.c) } }
      app.c.on_focus_hook = lambda {
        app.c.on_focus_hook = nil
        app.summon(t)
        app.focus(app.d)
      }
      app.a.on_blur_hook = lambda {
        app.a.on_blur_hook = nil
        side.dismiss
        app.focus(nil)
        app.summon(s)
      }
      app.focus(app.b)

      assert_same y, h.focused
    end
  end

  # The inner group's step is waiting, not lost: move_focus reports it, and
  # no enclosing group steps in its place.
  def test_move_focus_from_a_hook_reports_the_step_that_waits
    app = GroupsApp.new
    harness(app) do |h|
      moved = nil
      app.p.on_focus_hook = lambda {
        app.p.on_focus_hook = nil
        moved = app.move_focus(:down)
      }
      app.log.clear
      app.focus(app.p)

      assert moved
      assert_equal [%i[blur a], %i[focus p], %i[blur p], %i[focus q]], app.log
      assert_same app.q, h.focused
    end
  end

  # on_turned and the TurnedEvent follow the page being shown, as when the
  # turn runs at once.
  def test_a_codex_turn_from_a_hook_is_announced_once_its_page_is_shown
    app = BookApp.new
    harness(app) do
      app.a.on_blur_hook = -> { app.codex.turn_to(page: :two) }
      app.focus(app.a)
      app.log.clear
      app.focus(nil)

      assert_equal [%i[blur a], %i[turned two two]], app.log
    end
  end

  # What the hook queued besides focus runs as the error leaves, rather
  # than with some later, unrelated change.
  def test_a_hook_error_that_escapes_still_runs_the_summon_it_asked_for
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      overlay = ListOverlay.new(x)
      app.a.on_blur_hook = lambda {
        app.summon(overlay)
        raise Thaum::MissingMappedMethodError, "no such method"
      }
      assert_raises(Thaum::MissingMappedMethodError) { app.focus(app.b) }

      assert_includes app.thaum_overlays, overlay
      assert_same x, h.focused
    end
  end

  def test_on_focus_and_on_blur_alternate_across_a_cover_and_an_uncover
    app = FieldsApp.new
    harness(app) do |h|
      x = Field.new(:x, app.log)
      y = Field.new(:y, app.log)
      overlay = ListOverlay.new(x, y)
      app.log.clear
      app.summon(overlay)
      h.key(:tab)
      overlay.finish
      h.key(:tab)

      assert_equal [%i[blur a], %i[focus x], %i[blur x], %i[focus y], %i[blur y], %i[focus a],
                    %i[blur a], %i[focus b]], app.log
      assert_same app.b, h.focused
    end
  end
end
