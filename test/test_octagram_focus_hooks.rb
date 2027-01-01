# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# An Octagram contains focus while the focused Sigil is inside it (ADR 0014).
# on_focus_enter runs when that becomes true, on_focus_leave when it becomes
# false, and nothing runs for a move inside it. One change runs the old
# Sigil's on_blur, then on_focus_leave inner to outer, then on_focus_enter
# outer to inner, then the new Sigil's on_focus; Octagrams holding both
# Sigils run nothing. Overlays are Octagrams and get the hooks too; the App
# is not one and gets nothing.
class TestOctagramFocusHooks < Minitest::Test
  # A focusable Sigil that logs its focus hooks.
  class Field
    include Thaum::Sigil

    attr_reader :name
    attr_accessor :on_mount_hook, :on_blur_hook

    def initialize(name, log)
      @name = name
      @log  = log
    end

    def on_focus = @log << [:focus, @name]

    def on_blur
      @log << [:blur, @name]
      on_blur_hook&.call
    end

    def on_mount = on_mount_hook&.call
    def render(canvas:, theme:); end
  end

  # What every logging Octagram here logs. Each entry also says whether the
  # Octagram's layer held the keyboard and which Sigil was focused, so a test
  # can check either by reading the detailed log.
  module Logging
    attr_reader :name
    attr_accessor :on_enter_hook, :on_leave_hook, :on_mount_hook

    def on_focus_enter
      @log << [:enter, @name]
      detail << [:enter, @name, in_keyboard_layer?, @thaum_app&.focused_sigil&.name]
      on_enter_hook&.call
    end

    def on_focus_leave
      @log << [:leave, @name]
      detail << [:leave, @name, in_keyboard_layer?, @thaum_app&.focused_sigil&.name]
      on_leave_hook&.call
    end

    def on_mount
      @log << [:mount, @name]
      on_mount_hook&.call
    end

    def on_unmount = @log << [:unmount, @name]

    def detail = (@detail ||= [])

    # Each child on rows of its own, one per Sigil it holds.
    def partition
      kids = @children
      vertical do
        kids.each { |kid| region(height: Logging.rows(kid)) { kid } }
        region(height: :fill) { nil }
      end
    end

    def self.rows(node) = node.is_a?(Thaum::Sigil) ? 1 : node.children.sum { |kid| rows(kid) }
  end

  class Group
    include Thaum::Octagram
    include Logging

    attr_reader :children

    def initialize(name, log, *children)
      @name     = name
      @log      = log
      @children = children
    end
  end

  class ListOverlay
    include Thaum::Overlay
    include Logging

    attr_reader :children

    def initialize(name, log, *children)
      @name     = name
      @log      = log
      @children = children
    end

    def finish = conclude(:done)
  end

  # App > outer > [inner > [a, b], c], d, e
  class NestedApp
    include Thaum::App

    attr_reader :log, :a, :b, :c, :d, :e, :inner, :outer
    attr_accessor :show_outer

    def initialize
      @log   = []
      @a     = Field.new(:a, @log)
      @b     = Field.new(:b, @log)
      @c     = Field.new(:c, @log)
      @d     = Field.new(:d, @log)
      @e     = Field.new(:e, @log)
      @inner = Group.new(:inner, @log, @a, @b)
      @outer = Group.new(:outer, @log, @inner, @c)
      @show_outer = true
    end

    def partition
      outer = @show_outer ? @outer : nil
      d = @d
      e = @e
      vertical do
        region(height: 3) { outer }
        region(height: 1) { d }
        region(height: 1) { e }
        region(height: :fill) { nil }
      end
    end
  end

  # App > outer > [left > [a, b], right > [c]], d
  class SiblingsApp
    include Thaum::App

    attr_reader :log, :a, :b, :c, :d

    def initialize
      @log = []
      @a = Field.new(:a, @log)
      @b = Field.new(:b, @log)
      @c = Field.new(:c, @log)
      @d = Field.new(:d, @log)
      @outer = Group.new(:outer, @log, Group.new(:left, @log, @a, @b), Group.new(:right, @log, @c))
    end

    def partition
      outer = @outer
      d = @d
      vertical do
        region(height: 3) { outer }
        region(height: 1) { d }
        region(height: :fill) { nil }
      end
    end
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 20, rows: 10, &)

  # Focus a, with the log cleared after it.
  def from_a(app)
    app.focus(app.a)
    app.log.clear
  end

  def test_the_first_focus_enters_every_octagram_around_the_sigil_outer_to_inner
    app = NestedApp.new
    harness(app) do |h|
      assert_same app.a, h.focused
      hooks = app.log.reject { |(kind)| kind == :mount }

      assert_equal [%i[enter outer], %i[enter inner], %i[focus a]], hooks
    end
  end

  def test_a_focus_from_on_focus_enter_at_startup_waits_for_the_first_focus
    app = NestedApp.new
    app.outer.on_enter_hook = lambda {
      app.outer.on_enter_hook = nil
      app.focus(app.c)
    }
    harness(app) do |h|
      hooks = app.log.reject { |(kind)| kind == :mount }

      assert_equal [%i[enter outer], %i[enter inner], %i[focus a], %i[blur a], %i[leave inner], %i[focus c]], hooks
      assert_same app.c, h.focused
    end
  end

  def test_a_move_out_of_an_octagram_leaves_it_and_a_move_in_enters_it
    app = NestedApp.new
    harness(app) do
      from_a(app)
      app.focus(app.c)

      assert_equal [%i[blur a], %i[leave inner], %i[focus c]], app.log

      app.log.clear
      app.focus(app.a)

      assert_equal [%i[blur c], %i[enter inner], %i[focus a]], app.log
    end
  end

  def test_a_move_inside_an_octagram_runs_nothing_on_it
    app = NestedApp.new
    harness(app) do
      from_a(app)
      app.focus(app.b)

      assert_equal [%i[blur a], %i[focus b]], app.log
    end
  end

  def test_leaving_two_octagrams_runs_inner_then_outer_and_entering_runs_outer_then_inner
    app = NestedApp.new
    harness(app) do
      from_a(app)
      app.focus(app.d)

      assert_equal [%i[blur a], %i[leave inner], %i[leave outer], %i[focus d]], app.log

      app.log.clear
      app.focus(app.a)

      assert_equal [%i[blur d], %i[enter outer], %i[enter inner], %i[focus a]], app.log
    end
  end

  def test_an_octagram_holding_both_sigils_runs_nothing_between_the_leave_and_the_enter
    app = SiblingsApp.new
    harness(app) do
      app.focus(app.a)
      app.log.clear
      app.focus(app.c)

      assert_equal [%i[blur a], %i[leave left], %i[enter right], %i[focus c]], app.log
    end
  end

  def test_focused_sigil_is_the_new_sigil_in_every_hook_of_the_change
    app = NestedApp.new
    harness(app) do
      from_a(app)
      app.inner.detail.clear
      app.focus(app.d)
      app.focus(app.a)

      assert_equal [[:leave, :inner, true, :d], [:enter, :inner, true, :a]], app.inner.detail
    end
  end

  def test_octagram_in_keyboard_layer_is_true_while_its_layer_holds_the_keyboard
    app = NestedApp.new
    harness(app) do
      assert_predicate app.outer, :in_keyboard_layer?
      app.summon(ListOverlay.new(:ov, app.log, Field.new(:x, app.log)))

      refute_predicate app.outer, :in_keyboard_layer?
    end
  end

  def test_a_cover_leaves_with_in_keyboard_layer_false_and_the_uncover_enters_with_it_true
    app = NestedApp.new
    harness(app) do |h|
      from_a(app)
      overlay = ListOverlay.new(:ov, app.log, Field.new(:x, app.log))
      app.summon(overlay)

      assert_equal [%i[blur a], %i[leave inner], %i[leave outer], %i[mount ov], %i[enter ov], %i[focus x]],
                   app.log
      assert_equal [:leave, :outer, false, nil], app.outer.detail.last
      assert_equal [:enter, :ov, true, :x], overlay.detail.last

      app.log.clear
      overlay.finish

      assert_equal [%i[blur x], %i[leave ov], %i[unmount ov], %i[enter outer], %i[enter inner], %i[focus a]],
                   app.log
      assert_equal [:enter, :outer, true, :a], app.outer.detail.last
      assert_same app.a, h.focused
    end
  end

  def test_an_overlay_ending_leaves_its_octagrams_inner_to_outer_as_a_real_leave
    app = NestedApp.new
    harness(app) do
      from_a(app)
      x = Field.new(:x, app.log)
      group = Group.new(:group, app.log, x)
      overlay = ListOverlay.new(:ov, app.log, group)
      app.summon(overlay)
      app.log.clear
      overlay.finish

      assert_equal [%i[blur x], %i[leave group], %i[leave ov]], app.log.first(3)
      assert_equal [:leave, :group, true, nil], group.detail.last
      assert_equal [:leave, :ov, true, nil], overlay.detail.last
    end
  end

  def test_a_repartition_removing_an_octagram_that_contains_focus_leaves_it_before_it_unmounts
    app = NestedApp.new
    harness(app) do |h|
      from_a(app)
      app.show_outer = false
      app.repartition

      assert_equal [%i[blur a], %i[leave inner], %i[leave outer], %i[unmount inner], %i[unmount outer],
                    %i[focus d]], app.log
      assert_equal [:leave, :outer, true, nil], app.outer.detail.last
      assert_same app.d, h.focused
    end
  end

  # App > form > [a, b], c: a repartition drops a, and focus stays in form.
  class ShrinkingFormApp
    include Thaum::App

    attr_reader :log, :a, :b, :c, :form
    attr_accessor :show_c

    def initialize
      @show_c = true
      @log  = []
      @a    = Field.new(:a, @log)
      @b    = Field.new(:b, @log)
      @c    = Field.new(:c, @log)
      @form = Group.new(:form, @log, @a, @b)
    end

    def drop_a = @form.children.shift

    def partition
      form = @form
      c = @show_c ? @c : nil
      vertical do
        region(height: 2) { form }
        region(height: 1) { c }
        region(height: :fill) { nil }
      end
    end
  end

  def test_a_repartition_that_keeps_focus_inside_an_octagram_runs_nothing_on_it
    app = ShrinkingFormApp.new
    harness(app) do |h|
      app.log.clear
      app.drop_a
      app.form.repartition

      assert_equal [%i[blur a], %i[focus b]], app.log
      assert_same app.b, h.focused
    end
  end

  # The Octagram stays in the tree, but nothing in it (or anywhere) can take
  # focus once the repartition has run: it stops containing focus.
  def test_a_repartition_that_leaves_focus_nowhere_leaves_the_octagrams_that_stay
    app = ShrinkingFormApp.new
    harness(app) do |h|
      app.show_c = false
      app.repartition
      app.log.clear
      app.form.children.clear
      app.repartition

      assert_equal [%i[blur a], %i[leave form]], app.log
      assert_nil h.focused
    end
  end

  # App > box > [a], where a repartition swaps the box for a new one and
  # keeps a, still focused.
  class MovingApp
    include Thaum::App

    attr_reader :log, :a
    attr_accessor :box

    def initialize
      @log = []
      @a   = Field.new(:a, @log)
      @box = Group.new(:old, @log, @a)
    end

    def partition
      box = @box
      vertical do
        region(height: 1) { box }
        region(height: :fill) { nil }
      end
    end
  end

  def test_a_repartition_moving_the_focused_sigil_into_another_octagram_leaves_the_old_and_enters_the_new
    app = MovingApp.new
    harness(app) do |h|
      app.log.clear
      app.box = Group.new(:new, app.log, app.a)
      app.repartition

      assert_equal [%i[leave old], %i[unmount old], %i[mount new], %i[enter new]], app.log
      assert_same app.a, h.focused
    end
  end

  # App > [chrome, book], the book's pages each a Group of two Fields.
  class PagesApp
    include Thaum::App

    attr_reader :log, :book, :chrome

    def initialize
      @log    = []
      @chrome = Field.new(:chrome, @log)
      @book   = Book.new(@log)
    end

    def on_event(_event); end

    def partition
      chrome = @chrome
      book = @book
      vertical do
        region(height: 1)     { chrome }
        region(height: :fill) { book }
      end
    end
  end

  class Book
    include Thaum::Codex

    attr_reader :log

    def initialize(log)
      @log = log
      super()
    end

    page(:one) { Group.new(:one, log, Field.new(:one1, log), Field.new(:one2, log)) }
    page(:two) { Group.new(:two, log, Field.new(:two1, log), Field.new(:two2, log)) }

    def on_focus_enter = @log << %i[enter book]
    def on_focus_leave = @log << %i[leave book]
  end

  def test_a_codex_turn_leaves_the_page_turned_away_and_enters_the_shown_one_but_not_the_codex
    app = PagesApp.new
    harness(app) do |h|
      app.focus(app.book.current_page.children.first)
      app.log.clear
      app.book.turn_to(page: :two)

      assert_equal [%i[blur one1], %i[leave one], %i[unmount one], %i[mount two], %i[enter two], %i[focus two1]],
                   app.log
      assert_same app.book.current_page.children.first, h.focused
    end
  end

  def test_the_app_gets_no_hooks
    refute_respond_to NestedApp.new, :on_focus_enter
  end

  def test_octagram_has_no_op_defaults
    group = Class.new { include Thaum::Octagram }.new

    assert_nil group.on_focus_enter
    assert_nil group.on_focus_leave
  end

  def test_a_focus_from_on_focus_leave_waits_until_the_change_in_progress_has_focused
    app = NestedApp.new
    harness(app) do |h|
      from_a(app)
      app.inner.on_leave_hook = -> { app.focus(app.e) }
      app.focus(app.d)

      assert_equal [%i[blur a], %i[leave inner], %i[leave outer], %i[focus d], %i[blur d], %i[focus e]], app.log
      assert_same app.e, h.focused
    end
  end

  def test_a_focus_from_on_focus_enter_waits_until_the_change_in_progress_has_focused
    app = NestedApp.new
    harness(app) do |h|
      app.focus(app.d)
      app.log.clear
      app.outer.on_enter_hook = -> { app.focus(app.c) }
      app.focus(app.a)

      assert_equal [%i[blur d], %i[enter outer], %i[enter inner], %i[focus a], %i[blur a], %i[leave inner],
                    %i[focus c]], app.log
      assert_same app.c, h.focused
    end
  end

  def test_a_summon_from_on_focus_leave_waits_until_the_change_in_progress_has_focused
    app = NestedApp.new
    harness(app) do
      from_a(app)
      overlay = ListOverlay.new(:ov, app.log, Field.new(:x, app.log))
      app.inner.on_leave_hook = -> { app.summon(overlay) }
      app.focus(app.d)

      assert_equal [%i[blur a], %i[leave inner], %i[leave outer], %i[focus d], %i[blur d], %i[mount ov],
                    %i[enter ov], %i[focus x]], app.log
    end
  end

  def test_a_repartition_from_on_focus_leave_waits_until_the_change_in_progress_has_focused
    app = NestedApp.new
    harness(app) do |h|
      from_a(app)
      app.inner.on_leave_hook = lambda {
        app.show_outer = false
        app.repartition
      }
      app.focus(app.d)

      assert_equal [%i[blur a], %i[leave inner], %i[leave outer], %i[focus d], %i[unmount inner], %i[unmount outer]],
                   app.log
      assert_same app.d, h.focused
    end
  end

  # As from the covered Sigil's on_blur: the Sigil is remembered for the
  # covered layer and focused when the layer gets the keyboard back.
  def test_a_focus_from_on_focus_leave_during_a_cover_is_remembered_for_the_covered_layer
    app = NestedApp.new
    harness(app) do |h|
      from_a(app)
      app.outer.on_leave_hook = -> { app.focus(app.b) }
      overlay = ListOverlay.new(:ov, app.log, Field.new(:x, app.log))
      app.summon(overlay)

      assert_equal :x, h.focused.name
      app.outer.on_leave_hook = nil
      overlay.finish

      assert_same app.b, h.focused
    end
  end

  # A Field that logs its on_mount, for the tests that check no hook runs
  # on a node before it has mounted.
  def mount_logging_field(name, log)
    Field.new(name, log).tap { |field| field.on_mount_hook = -> { log << [:mount, name] } }
  end

  # The Overlay covering the layer below already holds the keyboard, but
  # has not mounted (its Sigils are not wired to it yet). A focus into it from
  # the cover's on_blur is neither dropped nor run early: it waits for the
  # Overlay to get the keyboard, once it and its nodes have mounted, and
  # takes the place of its initial_focus.
  def test_a_focus_from_on_blur_during_a_cover_into_the_opening_overlay_is_taken_once_it_has_mounted
    app = NestedApp.new
    harness(app) do |h|
      from_a(app)
      x = mount_logging_field(:x, app.log)
      overlay = ListOverlay.new(:ov, app.log, mount_logging_field(:s, app.log), Group.new(:group, app.log, x))
      app.a.on_blur_hook = -> { app.focus(x) }
      app.summon(overlay)

      assert_equal [%i[blur a], %i[leave inner], %i[leave outer], %i[mount ov], %i[mount s], %i[mount group],
                    %i[mount x], %i[enter ov], %i[enter group], %i[focus x]], app.log
      assert_same x, h.focused
    end
  end

  def test_a_focus_from_on_focus_leave_during_a_cover_into_the_opening_overlay_is_taken_once_it_has_mounted
    app = NestedApp.new
    harness(app) do |h|
      from_a(app)
      x = mount_logging_field(:x, app.log)
      overlay = ListOverlay.new(:ov, app.log, mount_logging_field(:s, app.log), Group.new(:group, app.log, x))
      app.outer.on_leave_hook = -> { app.focus(x) }
      app.summon(overlay)

      assert_equal [%i[blur a], %i[leave inner], %i[leave outer], %i[mount ov], %i[mount s], %i[mount group],
                    %i[mount x], %i[enter ov], %i[enter group], %i[focus x]], app.log
      assert_same x, h.focused
    end
  end

  # The Overlay's own on_mount asks later than the cover's hook did, so its
  # focus wins, and the one the hook asked for is forgotten rather than
  # kept for the next time the Overlay gets the keyboard back.
  def test_a_focus_from_the_opening_overlays_on_mount_wins_over_one_from_the_cover
    app = NestedApp.new
    harness(app) do |h|
      from_a(app)
      x = Field.new(:x, app.log)
      s = Field.new(:s, app.log)
      overlay = ListOverlay.new(:ov, app.log, s, x)
      overlay.on_mount_hook = -> { app.focus(s) }
      app.a.on_blur_hook = -> { app.focus(x) }
      app.summon(overlay)

      assert_equal [%i[blur a], %i[leave inner], %i[leave outer], %i[mount ov], %i[enter ov], %i[focus s]], app.log
      assert_same s, h.focused

      # Covered while nothing is focused, the Overlay keeps what it
      # remembers: nothing, so it falls back to initial_focus, not x.
      app.a.on_blur_hook = nil
      app.log.clear
      app.focus(nil)
      top = ListOverlay.new(:top, app.log, Field.new(:t, app.log))
      app.summon(top)
      top.finish

      refute_includes app.log, %i[focus x]
    end
  end

  # Any focus asked for during the Overlay's mount pass is later than the
  # cover's, even one that leaves nothing focused: the cover's request is
  # forgotten, and the Overlay falls back to its initial_focus.
  def test_a_focus_cleared_during_the_opening_overlays_mount_does_not_revive_the_covers
    app = NestedApp.new
    harness(app) do |h|
      from_a(app)
      s = Field.new(:s, app.log)
      x = Field.new(:x, app.log)
      s.on_mount_hook = -> { app.focus(s) }
      x.on_mount_hook = -> { app.focus(nil) }
      app.a.on_blur_hook = -> { app.focus(x) }
      app.summon(ListOverlay.new(:ov, app.log, s, x))

      refute_includes app.log, %i[focus x]
      assert_same s, h.focused
    end
  end

  # Ending an Overlay blurs its Sigil while the Overlay still holds the
  # keyboard, so a focus from that on_blur, or from the Overlay's
  # on_focus_leave, into the layer below is remembered for that layer and
  # taken once the Overlay has unmounted.
  def test_a_focus_from_on_blur_as_an_overlay_ends_is_taken_after_it_unmounts
    app = NestedApp.new
    harness(app) do |h|
      from_a(app)
      x = Field.new(:x, app.log)
      overlay = ListOverlay.new(:ov, app.log, x)
      app.summon(overlay)
      x.on_blur_hook = -> { app.focus(app.b) }
      app.log.clear
      overlay.finish

      assert_equal [%i[blur x], %i[leave ov], %i[unmount ov], %i[enter outer], %i[enter inner], %i[focus b]],
                   app.log
      assert_same app.b, h.focused
    end
  end

  def test_a_focus_from_on_focus_leave_as_an_overlay_ends_is_taken_after_it_unmounts
    app = NestedApp.new
    harness(app) do |h|
      from_a(app)
      overlay = ListOverlay.new(:ov, app.log, Field.new(:x, app.log))
      app.summon(overlay)
      overlay.on_leave_hook = -> { app.focus(app.b) }
      app.log.clear
      overlay.finish

      assert_equal [%i[blur x], %i[leave ov], %i[unmount ov], %i[enter outer], %i[enter inner], %i[focus b]],
                   app.log
      assert_same app.b, h.focused
    end
  end

  # An Overlay's own on_mount walk runs top-down, so an earlier Sigil's
  # on_mount can focus a Sigil inside an Octagram that hasn't mounted yet.
  # Its on_focus waits for its on_mount, and on_focus_enter waits with it, so
  # no Octagram hears it contains focus before its own on_mount.
  def test_on_focus_enter_waits_with_on_focus_for_a_sigil_that_is_not_mounted_yet
    app = NestedApp.new
    harness(app) do
      from_a(app)
      x = Field.new(:x, app.log)
      s = Field.new(:s, app.log)
      s.on_mount_hook = -> { app.focus(x) }
      overlay = ListOverlay.new(:ov, app.log, s, Group.new(:group, app.log, x))
      app.summon(overlay)

      assert_equal [%i[blur a], %i[leave inner], %i[leave outer], %i[mount ov], %i[mount group], %i[enter ov],
                    %i[enter group], %i[focus x]], app.log
    end
  end

  # on_focus_enter, run when a Sigil whose focus waited for its on_mount
  # mounts, is a focus hook like any other: a focus asked for there waits,
  # so the Sigil gets on_focus before on_blur.
  def test_a_focus_from_on_focus_enter_run_after_a_mount_waits_for_that_sigils_on_focus
    app = NestedApp.new
    harness(app) do |h|
      from_a(app)
      x = Field.new(:x, app.log)
      y = Field.new(:y, app.log)
      s = Field.new(:s, app.log)
      s.on_mount_hook = -> { app.focus(x) }
      group = Group.new(:group, app.log, x)
      group.on_enter_hook = lambda {
        group.on_enter_hook = nil
        app.focus(y)
      }
      app.summon(ListOverlay.new(:ov, app.log, s, group, y))

      tail = app.log.drop_while { |entry| entry != %i[enter ov] }

      assert_equal [%i[enter ov], %i[enter group], %i[focus x], %i[blur x], %i[leave group], %i[focus y]], tail
      assert_same y, h.focused
    end
  end

  # App > [one > [a], two, three > [x]]: a repartition moves a from one into
  # two, and one's on_focus_leave focuses x. That focus runs at once, as one
  # from on_blur during a repartition does; two never hears a hook, since
  # focus left before it was entered.
  class MoveThenFocusApp
    include Thaum::App

    attr_reader :log, :a, :x, :one, :two, :three

    def initialize
      @log   = []
      @a     = Field.new(:a, @log)
      @x     = Field.new(:x, @log)
      @one   = Group.new(:one, @log, @a)
      @two   = Group.new(:two, @log, Field.new(:t, @log))
      @three = Group.new(:three, @log, @x)
    end

    def move_a
      @one.children.delete(@a)
      @one.children << Field.new(:o, @log)
      @two.children.unshift(@a)
    end

    def partition
      one = @one
      two = @two
      three = @three
      vertical do
        region(height: 1) { one }
        region(height: 2) { two }
        region(height: 1) { three }
        region(height: :fill) { nil }
      end
    end
  end

  def test_a_focus_from_on_focus_leave_during_focus_repair_keeps_the_containing_octagrams_true
    app = MoveThenFocusApp.new
    harness(app) do |h|
      app.log.clear
      app.one.on_leave_hook = lambda {
        app.one.on_leave_hook = nil
        app.focus(app.x)
      }
      app.move_a
      app.repartition

      assert_equal [%i[leave one], %i[blur a], %i[enter three], %i[focus x]], app.log
      assert_same app.x, h.focused
      assert_equal [app.three], app.thaum_focus_containers
    end
  end

  # A removed Octagram's on_focus_leave holds nothing back: its focus runs
  # at once, and focus repair, which would pick d, leaves it.
  def test_a_focus_from_a_removed_octagrams_on_focus_leave_wins_over_focus_repair
    app = NestedApp.new
    harness(app) do |h|
      app.focus(app.a)
      app.outer.on_leave_hook = -> { app.focus(app.e) }
      app.log.clear
      app.show_outer = false
      app.repartition

      hooks = app.log.reject { |entry| entry.first == :unmount }

      assert_equal [%i[blur a], %i[leave inner], %i[leave outer], %i[focus e]], hooks
      assert_same app.e, h.focused
    end
  end

  # App > [box > [a], b] becomes App > [p > [c], q > [a], b]. p mounts
  # before q, and p's on_mount focuses a, already mounted: q hears
  # on_focus_enter only once it has mounted, when focus repair ends the
  # pass, rather than before its own on_mount.
  class RehomeApp
    include Thaum::App

    attr_reader :log, :a, :b, :p, :q
    attr_accessor :rehomed

    def initialize
      @log = []
      @a   = Field.new(:a, @log)
      @b   = Field.new(:b, @log)
      @box = Group.new(:box, @log, @a)
      @p   = Group.new(:p, @log, Field.new(:c, @log))
      @q   = Group.new(:q, @log, @a)
    end

    def partition
      first = @rehomed ? @p : @box
      second = @rehomed ? @q : nil
      b = @b
      vertical do
        region(height: 1) { first }
        region(height: 1) { second }
        region(height: 1) { b }
        region(height: :fill) { nil }
      end
    end
  end

  def test_an_octagram_waiting_for_its_on_mount_hears_on_focus_enter_after_it
    app = RehomeApp.new
    harness(app) do |h|
      app.focus(app.b)
      app.p.on_mount_hook = -> { app.focus(app.a) }
      app.log.clear
      app.rehomed = true
      app.repartition

      hooks = app.log.reject { |(kind, name)| kind == :mount && name == :c }

      assert_equal [%i[unmount box], %i[mount p], %i[blur b], %i[focus a], %i[mount q], %i[enter q]], hooks
      assert_same app.a, h.focused
    end
  end
end
