# frozen_string_literal: true

require "test_helper"
require "thaum/test"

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
