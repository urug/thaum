# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require "timeout"
require "support/mount_nesting"

# A node repartitioned out of the tree is detached: its app and handler
# chain are cleared (as ending an overlay does), walks already in flight skip it,
# and a repartition requested while another is running waits for it.
class TestRepartitionDetach < Minitest::Test
  include MountNesting

  Ping = Thaum::Event.define(:tag)
  # A node asking the App for decree n; the App answers with decree.
  DecreeAsked = Thaum::Event.define(:n)

  # Logs every lifecycle callback it receives as [hook, name, ...].
  class Probe
    include Thaum::Sigil

    attr_reader :name

    def initialize(name, log)
      @name = name
      @log  = log
    end

    def on_mount   = @log << [:mount, @name]
    def on_unmount = @log << [:unmount, @name]
    def on_tick(_) = @log << [:tick, @name]
    def on_decree(decree) = @log << [:decree, @name, decree[:n]]
  end

  # Two slots, A then B; `swap!` replaces B with a fresh C.
  class SwapApp
    include Thaum::App

    event_mapping DecreeAsked => :decree_asked

    def change_decree(hash) = decree(hash)

    attr_reader :log, :a, :b, :c
    attr_accessor :on_a_tick, :on_a_decree

    def initialize
      @log = []
      @a = Probe.new(:a, @log)
      @b = Probe.new(:b, @log)
      @swapped = false
    end

    def swap!
      @swapped = true
      @c = Probe.new(:c, @log)
      repartition
    end

    def partition
      vertical do
        region(height: 1) { @a }
        region(height: 1) { @swapped ? @c : @b }
      end
    end

    def on_event(event) = @log << [:app_event, event]

    private

    def decree_asked(event) = decree(n: event.n)
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 3, &)

  # --- detach -------------------------------------------------------------

  def test_removed_sigil_is_detached_from_app_and_handler_chain
    app = SwapApp.new
    harness(app) do
      app.swap!

      assert_nil app.b.thaum_app
      assert_nil app.b.thaum_handler_parent
      assert_same app, app.c.thaum_app
    end
  end

  def test_removed_sigil_cannot_emit_into_the_live_app
    app = SwapApp.new
    harness(app) do
      app.swap!
      app.log.clear
      app.b.emit(Ping.new(tag: :b))

      assert_empty app.log
    end
  end

  # --- dismiss handler of an overlay whose opener left ---------------------

  # Summons a dialog whose dismiss handler emits through the opener itself.
  module DialogOpener
    def open_dialog(ran)
      summon(TestSupport::PlacedOverlay.new(Thaum::Text.new(content: "dlg"))) do |on|
        on.dismiss do
          ran << :dismiss
          emit(Ping.new(tag: :late))
        end
      end
    end
  end

  class RowSigil
    include Thaum::Sigil
    include DialogOpener

    def render(canvas:, theme:); end
  end

  class RowOctagram
    include Thaum::Octagram
    include DialogOpener

    def partition
      vertical { region(height: 1) { Thaum::Text.new(content: "row") } }
    end
  end

  # Holds one row, rebuilt as a fresh object by `rebuild!`; Rows itself
  # survives, so it is the opener's former chain.
  class Rows
    include Thaum::Octagram

    attr_reader :row

    def initialize(log, row_class)
      @log = log
      @row_class = row_class
      @row = row_class.new
    end

    def rebuild!
      @row = @row_class.new
      repartition
    end

    def partition
      row = @row
      vertical { region(height: 1) { row } }
    end

    def on_event(event) = @log << [:rows, event.tag]
  end

  class RowsApp
    include Thaum::App

    event_mapping Ping => :pinged

    attr_reader :log, :rows

    def initialize(row_class)
      @log = []
      @rows = Rows.new(@log, row_class)
    end

    def partition
      rows = @rows
      vertical do
        region(height: 1) { rows }
        region(height: :fill) { nil }
      end
    end

    def pinged(event) = @log << [:app_mapped, event.tag]
    def on_event(event) = @log << [:app_event, event.tag]
  end

  class RecordingSink
    attr_reader :lines

    def initialize = @lines = []
    def open = self
    def write(line) = (@lines << line) && nil
    def close = nil
  end

  def assert_dismiss_emit_through_left_behind_opener_is_dropped(row_class)
    Thaum::Log.sink = (sink = RecordingSink.new)
    app = RowsApp.new(row_class)
    ran = []
    _, err = capture_io do
      harness(app) do
        opener = app.rows.row
        opener.open_dialog(ran)
        app.rows.rebuild!

        assert_nil opener.thaum_root
        assert_empty app.thaum_overlays
      end
    end

    assert_equal [:dismiss], ran
    assert_empty app.log
    assert_empty sink.lines
    assert_empty err
  ensure
    Thaum::Log.sink = nil
  end

  def test_dismiss_handler_emitting_through_a_sigil_opener_that_left_the_tree_is_dropped_silently
    assert_dismiss_emit_through_left_behind_opener_is_dropped(RowSigil)
  end

  def test_dismiss_handler_emitting_through_an_octagram_opener_that_left_the_tree_is_dropped_silently
    assert_dismiss_emit_through_left_behind_opener_is_dropped(RowOctagram)
  end

  # --- walks in flight ----------------------------------------------------

  # Holds A and a slot after it, B until `swap!` puts a fresh C there.
  # Being their parent, it ticks before both, whatever their order.
  class SwapOctagram
    include Thaum::Octagram

    attr_reader :a, :b, :c

    def initialize(log)
      @log = log
      @a = Probe.new(:a, log)
      @b = Probe.new(:b, log)
    end

    def swap!
      @c = Probe.new(:c, @log)
      repartition
    end

    def partition
      vertical do
        region(height: 1) { @a }
        region(height: 1) { @c || @b }
      end
    end
  end

  # The App's whole tree is one SwapOctagram.
  class HolderApp
    include Thaum::App

    attr_reader :log, :holder

    def initialize
      @log    = []
      @holder = SwapOctagram.new(@log)
    end

    def partition
      vertical { region(height: :fill) { @holder } }
    end
  end

  def test_repartition_from_a_timer_skips_the_removed_sigil_in_that_tick
    app = HolderApp.new
    harness(app) do |h|
      app.holder.after(0.05) { app.holder.swap! }
      app.log.clear
      h.tick

      # The holder's timer fires within the walk but before A and B, whose
      # order is not promised: B, in the walk but gone by its turn, is
      # skipped, and C, mounted mid-tick, waits for the next tick.
      assert_equal [%i[mount c], %i[tick a], %i[unmount b]], app.log.sort
      assert_operator app.log.index(%i[unmount b]), :<, app.log.index(%i[tick a])

      app.log.clear
      h.tick

      assert_equal [%i[tick a], %i[tick c]], app.log.sort
    end
  end

  # Grows the App's tree by one region on `grow!`, removing nothing.
  class GrowApp
    include Thaum::App

    attr_reader :log, :a, :b, :c

    def initialize
      @log = []
      @a = Probe.new(:a, @log)
      @b = Probe.new(:b, @log)
    end

    def grow!
      @c = Probe.new(:c, @log)
      repartition
    end

    def partition
      vertical do
        region(height: 1) { @a }
        region(height: 1) { @b }
        region(height: 1) { @c } if @c
      end
    end
  end

  def test_a_sigil_added_to_the_apps_tree_from_a_timer_waits_for_the_next_tick
    app = GrowApp.new
    harness(app) do |h|
      app.a.after(0.05) { app.grow! }
      app.log.clear
      h.tick

      # A's timer mounts C just before A's on_tick, yet C is not ticked: the
      # walk is over the tree as it stood when the tick began. Siblings'
      # order is not promised, so A and B are compared unordered.
      assert_operator app.log.index(%i[mount c]), :<, app.log.index(%i[tick a])
      assert_equal [%i[mount c], %i[tick a], %i[tick b]], app.log.sort

      app.log.clear
      h.tick

      assert_equal [%i[tick a], %i[tick b], %i[tick c]], app.log.sort
    end
  end

  # Two slots, A and B; `replace!(probe)` puts a fresh C in that one's slot.
  class RivalApp
    include Thaum::App

    def change_decree(hash) = decree(hash)

    attr_reader :log, :a, :b, :c

    def initialize
      @log   = []
      @a     = Probe.new(:a, @log)
      @b     = Probe.new(:b, @log)
      @slots = [@a, @b]
    end

    def replace!(probe)
      @c = Probe.new(:c, @log)
      @slots = @slots.map { |slot| slot.equal?(probe) ? @c : slot }
      repartition
    end

    def partition
      slots = @slots
      vertical { slots.each { |slot| region(height: 1) { slot } } }
    end
  end

  # Siblings' order is not promised, so A and B both get `hook`, and
  # whichever runs it first replaces the other with C.
  def arm_rivals(app, hook)
    [[app.a, app.b], [app.b, app.a]].each do |probe, other|
      probe.define_singleton_method(hook) do |*args|
        super(*args)
        @thaum_app.replace!(other) unless @thaum_app.c
      end
    end
  end

  def rivals_in_order(app, first_name) = first_name == :a ? [app.a, app.b] : [app.b, app.a]

  def test_repartition_from_on_decree_reaches_the_new_sigil_not_the_removed_one
    app = RivalApp.new
    harness(app) do
      arm_rivals(app, :on_decree)
      app.log.clear
      app.change_decree(n: 1)
      first, removed = rivals_in_order(app, app.log.first[1])

      assert_equal [[:decree, first.name, 1], [:unmount, removed.name], %i[mount c], [:decree, :c, 1]], app.log
    end
  end

  def test_sigil_mounted_by_a_later_repartition_gets_the_current_decree
    app = SwapApp.new
    harness(app) do
      app.change_decree(n: 1)
      app.log.clear
      app.swap!

      assert_equal [%i[unmount b], %i[mount c], [:decree, :c, 1]], app.log
    end
  end

  def test_sigil_mounted_before_any_decree_gets_no_on_decree
    app = SwapApp.new
    harness(app) do
      app.log.clear
      app.swap!

      assert_equal [%i[unmount b], %i[mount c]], app.log
    end
  end

  def test_repartition_from_on_mount_at_startup_does_not_mount_the_removed_sigil
    app = RivalApp.new
    arm_rivals(app, :on_mount)
    harness(app) do
      first, removed = rivals_in_order(app, app.log.first[1])

      assert_equal [[:mount, first.name], %i[mount c]], app.log
      assert_nil removed.thaum_app
    end
  end

  # --- detached Octagram --------------------------------------------------

  class Box
    include Thaum::Octagram

    attr_accessor :grown
    attr_reader :leaf1, :leaf2

    def initialize(log)
      @leaf1 = Probe.new(:leaf1, log)
      @leaf2 = Probe.new(:leaf2, log)
    end

    def partition
      vertical do
        region(height: 1) { @leaf1 }
        region(height: 1) { @leaf2 } if grown
      end
    end
  end

  class BoxApp
    include Thaum::App

    attr_reader :log, :box
    attr_accessor :show_box

    def initialize
      @log = []
      @box = Box.new(@log)
      @show_box = true
    end

    def partition
      vertical do
        region(height: 2) { @box } if show_box
        region(height: 1) { Thaum::Text.new(content: "x") }
      end
    end
  end

  def test_removed_octagram_and_its_leaves_are_detached
    app = BoxApp.new
    harness(app) do
      app.show_box = false
      app.repartition

      assert_nil app.box.thaum_app
      assert_nil app.box.thaum_handler_parent
      assert_nil app.box.leaf1.thaum_app
      assert_nil app.box.leaf1.thaum_handler_parent
    end
  end

  def test_repartition_of_a_removed_octagram_is_a_no_op
    app = BoxApp.new
    harness(app) do
      app.show_box = false
      app.repartition
      app.log.clear

      app.box.grown = true
      app.box.repartition

      assert_empty app.log
      assert_nil app.box.leaf2.thaum_app
      refute_includes app.thaum_leaf_sigils, app.box.leaf2
    end
  end

  # --- re-entrant repartition ---------------------------------------------

  # Each generation builds fresh Q and R; Q's on_mount asks the App to
  # repartition once (to generation 3), during the outer repartition.
  class GenApp
    include Thaum::App

    attr_reader :log, :sigils
    attr_accessor :gen

    def initialize
      @log = []
      @gen = 1
      @sigils = {}
    end

    def partition
      q = (@sigils[:"q#{gen}"] ||= Probe.new(:"q#{gen}", @log))
      r = (@sigils[:"r#{gen}"] ||= Probe.new(:"r#{gen}", @log))
      if gen == 2
        app = self
        q.define_singleton_method(:on_mount) do
          super()
          app.gen = 3
          app.repartition
        end
      end
      vertical do
        region(height: 1) { q }
        region(height: 1) { r }
      end
    end
  end

  def test_repartition_requested_during_a_repartition_runs_after_it
    app = GenApp.new
    harness(app) do
      app.log.clear
      app.gen = 2
      app.repartition

      assert_equal [
        %i[unmount q1], %i[unmount r1], %i[mount q2], %i[mount r2],
        %i[unmount q2], %i[unmount r2], %i[mount q3], %i[mount r3]
      ], app.log
      assert_equal %i[q3 r3], app.thaum_leaf_sigils.map(&:name)
      %i[q1 r1 q2 r2].each { |n| assert_nil app.sigils[n].thaum_app, "#{n} should be detached" }
    end
  end

  # Every mount asks for another repartition, and every partition builds a
  # fresh Sigil, so the queue never empties on its own.
  class Spawner
    include Thaum::Sigil

    def on_mount = @thaum_app.repartition
    def render(canvas:, theme:) = canvas.text(content: "spawn", fg: theme.fg)
  end

  class SpawnApp
    include Thaum::App

    def partition
      vertical { region(height: 1) { Spawner.new } }
    end
  end

  def test_runaway_deferred_repartitions_are_capped_and_logged_once
    app = SpawnApp.new
    rendered = nil
    _, err = capture_io do
      Timeout.timeout(5) do
        harness(app) { |h| rendered = h.text }
      end
    end

    assert_includes rendered, "spawn"
    assert_empty app.instance_variable_get(:@deferred_repartitions)
    assert_equal 1, err.scan("deferred repartitions").size, err
    assert_includes err, "TestRepartitionDetach::SpawnApp#repartition"
  end

  # --- review follow-ups -------------------------------------------------

  # A memoized Octagram partitions fresh leaves; a later sibling raises.
  class FreshBox
    include Thaum::Octagram

    def partition
      vertical { region(height: 1) { Thaum::Text.new(content: "fresh") } }
    end
  end

  class HalfBuiltApp
    include Thaum::App

    attr_reader :box
    attr_accessor :broken

    def initialize = (@box = FreshBox.new)

    def partition
      vertical do
        region(height: 1) { @box }
        region(height: 1) { broken ? raise("boom") : Thaum::Text.new(content: "tail") }
      end
    end
  end

  def test_raising_partition_restores_children_that_already_re_partitioned
    app = HalfBuiltApp.new
    harness(app) do |h|
      old_leaf = app.box.thaum_subtree_leaves.first
      old_rect = old_leaf.rect
      app.broken = true
      capture_io { h.resize(20, 3) }

      assert_equal [old_leaf], app.box.thaum_subtree_leaves
      assert_same app.thaum_leaf_sigils, app.box.thaum_leaf_sigils
      assert_equal old_rect, old_leaf.rect
      assert_same app, app.thaum_leaf_sigils.first.thaum_app
    end
  end

  def test_pass_that_raises_drops_repartitions_queued_during_it
    app = GenApp.new
    harness(app) do
      app.define_singleton_method(:thaum_validate_focus_order_tree) { raise Thaum::FocusOrderError, "bad" }
      app.gen = 2
      assert_raises(Thaum::FocusOrderError) { app.repartition }

      assert_empty app.instance_variable_get(:@deferred_repartitions)
    end
  end

  def test_later_plain_request_keeps_an_earlier_explicit_rect
    app = SwapApp.new
    wide = Thaum::Rect.new(x: 0, y: 0, width: 40, height: 3)
    harness(app) do
      # C's on_mount runs inside swap!'s pass, so both requests are queued.
      app.define_singleton_method(:swap!) do
        @swapped = true
        @c = Probe.new(:c, @log)
        @c.define_singleton_method(:on_mount) do
          @thaum_app.repartition(rect: wide)
          @thaum_app.repartition
        end
        repartition
      end
      app.swap!

      assert_equal wide, app.rect
    end
  end

  def test_octagram_never_wired_to_an_app_can_repartition
    box = Box.new([])
    box.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 10, height: 2))
    box.grown = true
    box.repartition

    assert_equal [box.leaf1, box.leaf2], box.thaum_subtree_leaves
  end

  # --- second review round -------------------------------------------------

  # swap! replaces B with C and D; C's on_mount asks the App for a new
  # decree, which the App's mapping sets while C is still in on_mount.
  class PairApp
    include Thaum::App

    event_mapping DecreeAsked => :decree_asked

    def change_decree(hash) = decree(hash)

    attr_reader :log, :c, :d

    def initialize
      @log = []
      @b = Probe.new(:b, @log)
      @swapped = false
    end

    def swap!
      @swapped = true
      @c = Probe.new(:c, @log)
      @d = Probe.new(:d, @log)
      @c.define_singleton_method(:on_mount) do
        super()
        emit(DecreeAsked.new(n: 2))
      end
      repartition
    end

    def partition
      vertical do
        if @swapped
          region(height: 1) { @c }
          region(height: 1) { @d }
        else
          region(height: 1) { @b }
        end
      end
    end

    private

    def decree_asked(event) = decree(n: event.n)
  end

  def test_decree_asked_for_from_on_mount_skips_nodes_not_yet_mounted
    app = PairApp.new
    harness(app) do
      app.change_decree(n: 1)
      app.log.clear
      app.swap!

      d_events = app.log.select { |e| e[1] == :d }

      assert_equal [%i[mount d], [:decree, :d, 2]], d_events
    end
  end

  def test_overlay_summoned_after_decree_gets_it_after_on_mount
    app = SwapApp.new
    harness(app) do
      app.change_decree(n: 3)
      app.log.clear
      app.summon(TestSupport::PlacedOverlay.new(Probe.new(:m, app.log), width: 4))

      assert_equal [%i[mount m], [:decree, :m, 3]], app.log
    end
  end

  # decree in App#on_mount runs before the startup mount walk.
  class EarlyDecreeApp
    include Thaum::App

    attr_reader :log

    def initialize
      @log = []
      @a = Probe.new(:a, @log)
    end

    def on_mount = decree(n: 7)

    def partition
      vertical { region(height: 1) { @a } }
    end
  end

  def test_decree_set_in_app_on_mount_reaches_sigils_after_their_on_mount
    app = EarlyDecreeApp.new
    harness(app) do
      assert_equal [%i[mount a], [:decree, :a, 7]], app.log
    end
  end

  # A keyed notes Sigil that keeps what is typed into it, shown or hidden
  # by `toggle!`.
  class NotesProbe < Probe
    attr_reader :typed

    def on_key(event) = (@typed = "#{@typed}#{event.key}")
  end

  class ToggleApp
    include Thaum::App

    def change_decree(hash) = decree(hash)

    attr_reader :log

    def initialize
      @log = []
      @shown = true
    end

    def notes = member(:notes)

    def toggle!
      @shown = !@shown
      repartition
    end

    def partition
      vertical do
        region(height: 1) { member(:notes) { NotesProbe.new(:notes, @log) } } if @shown
        region(height: 1) { Thaum::Text.new(content: "x") }
      end
    end
  end

  # Out of the tree it misses n: 2 and n: 3; back in, it is handed only
  # the current decree, once, after its on_mount, and keeps its own state.
  def test_sigil_that_mounts_again_gets_only_the_current_decree_and_keeps_its_state
    app = ToggleApp.new
    harness(app) do |h|
      notes = app.notes
      app.focus(notes)
      h.type("hi")
      app.change_decree(n: 1)
      app.log.clear
      app.toggle!
      app.change_decree(n: 2)
      app.change_decree(n: 3)
      app.toggle!

      assert_same notes, app.notes
      assert_equal [%i[unmount notes], %i[mount notes], [:decree, :notes, 3]], app.log
      assert_equal "hi", notes.typed
    end
  end

  # --- exactly once per decree, per node ----------------------------------

  # A asks the App for a decree from its own on_mount, and the App's
  # mapping sets it while A is still in on_mount; B, mounted after it,
  # asks for nothing.
  class SelfDecreeApp
    include Thaum::App

    event_mapping DecreeAsked => :decree_asked

    def change_decree(hash) = decree(hash)

    attr_reader :log, :a, :b

    def initialize
      @log = []
      @a = Probe.new(:a, @log)
      @b = Probe.new(:b, @log)
      @a.define_singleton_method(:on_mount) do
        super()
        emit(DecreeAsked.new(n: 1))
      end
    end

    def partition
      vertical do
        region(height: 1) { @a }
        region(height: 1) { @b }
      end
    end

    private

    def decree_asked(event) = decree(n: event.n)
  end

  def test_sigil_asking_for_decree_from_its_own_on_mount_gets_it_once
    app = SelfDecreeApp.new
    harness(app) do
      a_events = app.log.select { |e| e[1] == :a }

      assert_equal [%i[mount a], [:decree, :a, 1]], a_events
    end
  end

  def test_sigil_mounted_after_another_asked_for_a_decree_gets_it_once
    app = SelfDecreeApp.new
    harness(app) do
      b_events = app.log.select { |e| e[1] == :b }

      assert_equal [%i[mount b], [:decree, :b, 1]], b_events
    end
  end

  def test_decree_changed_after_mount_still_reaches_the_sigil_that_set_it
    app = SelfDecreeApp.new
    harness(app) do
      app.log.clear
      app.change_decree(n: 2)

      # Siblings' order is not promised.
      assert_equal [[:decree, :a, 2], [:decree, :b, 2]], app.log.sort
    end
  end

  # E, before A, answers A's n: 1 by calling an App method that issues
  # a decree again (E can't emit from on_decree), so A's delivery
  # resumes and hands A the stale n: 1 after the newer n: 2.
  def test_sigil_whose_asked_decree_is_superseded_mid_delivery_ends_on_the_current_decree
    app = SelfDecreeApp.new
    bumper = Probe.new(:e, app.log)
    bumper.define_singleton_method(:on_decree) do |decree|
      super(decree)
      @thaum_app.change_decree(n: 2) if decree[:n] == 1
    end
    app.define_singleton_method(:partition) do
      vertical do
        region(height: 1) { bumper }
        region(height: 1) { @a }
      end
    end
    harness(app) do
      a_decrees = app.log.select { |e| e[0] == :decree && e[1] == :a }

      assert_equal [:decree, :a, 2], a_decrees.last
    end
  end

  # E, before A, raises on A's n: 1, so that delivery never reaches A.
  def test_sigil_whose_asked_decree_never_reached_it_gets_it_after_on_mount
    app = SelfDecreeApp.new
    broken = Probe.new(:e, app.log)
    broken.define_singleton_method(:on_decree) { |_| raise "broken" }
    app.define_singleton_method(:partition) do
      vertical do
        region(height: 1) { broken }
        region(height: 1) { @a }
      end
    end
    capture_io do
      harness(app) do
        a_events = app.log.select { |e| e[1] == :a }

        assert_equal [%i[mount a], [:decree, :a, 1]], a_events
      end
    end
  end

  def test_sigil_mounted_by_repartition_asking_for_decree_from_on_mount_gets_it_once
    app = PairApp.new
    harness(app) do
      app.change_decree(n: 1)
      app.log.clear
      app.swap!

      c_events = app.log.select { |e| e[1] == :c }

      assert_equal [%i[mount c], [:decree, :c, 2]], c_events
    end
  end

  def test_overlay_sigil_asking_for_decree_from_its_own_on_mount_gets_it_once
    app = SwapApp.new
    harness(app) do
      app.change_decree(n: 3)
      app.log.clear
      sigil = Probe.new(:m, app.log)
      sigil.define_singleton_method(:on_mount) do
        super()
        emit(DecreeAsked.new(n: 4))
      end
      app.summon(TestSupport::PlacedOverlay.new(sigil, width: 4))
      m_events = app.log.select { |e| e[1] == :m }

      assert_equal [%i[mount m], [:decree, :m, 4]], m_events
    end
  end

  # An Octagram that logs as Probe does and asks the App for a decree
  # from on_mount.
  class DecreeOctagram
    include Thaum::Octagram

    def initialize(log) = (@log = log)

    def on_mount
      @log << %i[mount oct]
      emit(DecreeAsked.new(n: 5))
    end

    def on_decree(decree) = @log << [:decree, :oct, decree[:n]]

    def partition
      vertical { region(height: 1) { Thaum::Text.new(content: "o") } }
    end
  end

  class DecreeOctagramApp
    include Thaum::App

    event_mapping DecreeAsked => :decree_asked

    attr_reader :log

    def initialize
      @log = []
      @oct = DecreeOctagram.new(@log)
    end

    def partition
      vertical { region(height: 1) { @oct } }
    end

    private

    def decree_asked(event) = decree(n: event.n)
  end

  def test_octagram_asking_for_decree_from_its_own_on_mount_gets_it_once
    app = DecreeOctagramApp.new
    harness(app) do
      assert_equal [%i[mount oct], [:decree, :oct, 5]], app.log
    end
  end

  # Q's on_mount queues an App repartition; once armed, the second
  # validation (the queued pass, not the outer one) raises.
  class QueuedFailApp < GenApp
    attr_accessor :fail_next_validation

    def thaum_validate_focus_order_tree
      if fail_next_validation
        @validations = (@validations || 0) + 1
        raise Thaum::FocusOrderError, "queued pass broke focus_order" if @validations == 2
      end
      super
    end
  end

  def test_queued_pass_that_raises_is_logged_not_raised_from_the_outer_call
    app = QueuedFailApp.new
    harness(app) do
      app.fail_next_validation = true
      app.gen = 2
      _, err = capture_io { app.repartition }

      assert_includes err, "queued pass broke focus_order"
      assert_empty app.instance_variable_get(:@deferred_repartitions)
    end
  end

  class Inner
    include Thaum::Octagram

    def initialize(log) = (@log = log)
    def on_unmount = @log << %i[unmount inner]

    def partition
      vertical { region(height: 1) { Thaum::Text.new(content: "i") } }
    end
  end

  class Outer
    include Thaum::Octagram

    def initialize(log)
      @log = log
      @inner = Inner.new(log)
    end

    def on_unmount = @log << %i[unmount outer]

    def partition
      vertical { region(height: 1) { @inner } }
    end
  end

  class NestApp
    include Thaum::App

    attr_reader :log
    attr_accessor :shown

    def initialize
      @log = []
      @outer = Outer.new(@log)
      @shown = true
    end

    def partition
      vertical do
        region(height: 1) { @outer } if shown
        region(height: 1) { Thaum::Text.new(content: "x") }
      end
    end
  end

  def test_removed_octagrams_unmount_inner_before_outer
    app = NestApp.new
    harness(app) do
      app.shown = false
      app.repartition

      assert_equal [%i[unmount inner], %i[unmount outer]], app.log
    end
  end

  # Hides a Section (an Octagram around a FormPanel) until `shown` is set.
  class LateSectionApp
    include Thaum::App

    attr_reader :log, :section
    attr_accessor :shown

    def initialize
      @log     = []
      @section = MountNesting::Section.new(:section, @log)
    end

    def partition
      section = @section
      vertical do
        region(height: 2) { section } if shown
        region(height: 1) { Thaum::Text.new(content: "x") }
      end
    end
  end

  def test_added_octagrams_mount_before_everything_inside_them
    app = LateSectionApp.new
    harness(app) do
      app.shown = true
      app.repartition

      assert_section_mounted_outside_in(app.log, app.section)
    end
  end

  # --- emitting from on_unmount -------------------------------------------

  # Emits a Ping tagged with its name from its own on_unmount.
  class Farewell
    include Thaum::Sigil

    def initialize(name) = @name = name
    def on_unmount = emit(Ping.new(tag: @name))
    def render(canvas:, theme:); end
  end

  # Logs what bubbles up to it as [name, tag] and passes it on.
  module PassesOn
    def on_event(event)
      @log << [@name, event.tag]
      emit(event)
    end
  end

  # Wraps a Farewell and emits its own Ping from on_unmount.
  class FarewellBox
    include Thaum::Octagram
    include PassesOn

    def initialize(log)
      @log = log
      @name = :box
    end

    def on_unmount = emit(Ping.new(tag: :box))

    def partition
      vertical { region(height: 1) { Farewell.new(:chip) } }
    end
  end

  # Wraps a FarewellBox, so the box has a parent that is leaving too.
  class FarewellShell
    include Thaum::Octagram
    include PassesOn

    def initialize(log)
      @log = log
      @name = :shell
    end

    def partition
      log = @log
      vertical { region(height: 1) { FarewellBox.new(log) } }
    end
  end

  # Builds a fresh FarewellShell on every pass, so each repartition
  # removes the shell, the box and its Sigil together.
  class FarewellApp
    include Thaum::App

    attr_reader :log

    def initialize = (@log = [])

    def partition
      log = @log
      vertical { region(height: 1) { FarewellShell.new(log) } }
    end

    def on_event(event) = @log << [:app, event.tag]
  end

  def test_an_event_emitted_from_on_unmount_reaches_the_enclosing_octagram_that_is_leaving_too
    app = FarewellApp.new
    harness(app) do
      app.log.clear
      app.repartition

      chip_events = app.log.select { |_, tag| tag == :chip }

      assert_equal [%i[box chip], %i[shell chip], %i[app chip]], chip_events
    end
  end

  def test_an_event_an_octagram_emits_from_its_own_on_unmount_reaches_the_enclosing_octagram_that_is_leaving_too
    app = FarewellApp.new
    harness(app) do
      app.log.clear
      app.repartition

      box_events = app.log.select { |_, tag| tag == :box }

      assert_equal [%i[shell box], %i[app box]], box_events
    end
  end

  # --- emitting from on_unmount during a decree delivery ------------------

  ChipGoneEvent = Thaum::Event.define(:tag)

  # Logs its unmount, then emits ChipGoneEvent. The log entry comes first,
  # since the emit raises during a decree delivery and ends on_unmount.
  class TagChip
    include Thaum::Sigil

    def initialize(tag, log)
      @tag = tag
      @log = log
    end

    def on_unmount
      @log << [:unmount, @tag]
      emit(ChipGoneEvent.new(tag: @tag))
    end

    def render(canvas:, theme:); end
  end

  # An Octagram around one TagChip that also emits ChipGoneEvent from its
  # own on_unmount.
  class TagBox
    include Thaum::Octagram

    def initialize(tag, log)
      @tag  = tag
      @log  = log
      @chip = TagChip.new(:"#{tag}_chip", log)
    end

    def on_unmount
      @log << [:unmount, @tag]
      emit(ChipGoneEvent.new(tag: @tag))
    end

    def partition
      chip = @chip
      vertical { region(height: 1) { chip } }
    end
  end

  # Shows a member for each tag in the decree, built once per tag, so a
  # decree that drops a tag repartitions that member out of the tree.
  # `build` makes the member for a tag: a TagChip or a TagBox.
  class TagsPanel
    include Thaum::Octagram

    def initialize(log, &build)
      @log     = log
      @build   = build
      @members = {}
      @tags    = %i[ruby rust]
    end

    def on_decree(decree)
      @log << %i[decree panel]
      @tags = decree[:tags]
      repartition
    end

    def on_event(event)
      @log << [:panel, event]
      emit(event)
    end

    def partition
      members = @tags.map { |tag| @members[tag] ||= @build.call(tag, @log) }
      vertical { members.each { |member| region(height: 1) { member } } }
    end
  end

  # Logs the decrees it is handed.
  class DecreeProbe
    include Thaum::Sigil

    def initialize(name, log)
      @name = name
      @log  = log
    end

    def on_decree(_decree) = @log << [:decree, @name]
    def render(canvas:, theme:); end
  end

  # A TagsPanel, then a DecreeProbe after it. `refresh` issues the decree
  # from App code.
  class TagsApp
    include Thaum::App

    attr_reader :log

    def initialize(&)
      @log   = []
      @panel = TagsPanel.new(@log, &)
      @tail  = DecreeProbe.new(:tail, @log)
    end

    def refresh(tags) = decree(tags:)

    def partition
      panel = @panel
      tail  = @tail
      vertical do
        region(height: 2) { panel }
        region(height: 1) { tail }
      end
    end

    def on_event(event) = @log << [:app, event]
  end

  # The App drops :rust, so the TagsPanel's on_decree repartitions it out.
  # The emit from `leaving`'s on_unmount is logged and reaches neither the
  # TagsPanel nor the App, and the delivery goes on: the DecreeProbe beside
  # the TagsPanel and the one in the open Overlay still get the decree.
  def assert_emit_from_unmount_during_decree_is_logged_not_delivered(app, leaving:, unmounted:)
    Thaum::Test::Harness.run(app, cols: 10, rows: 4) do |h|
      app.summon(TestSupport::PlacedOverlay.new(DecreeProbe.new(:overlaid, app.log), y: 3))
      app.log.clear

      _out, err = capture_io do
        app.refresh(%i[ruby])
        h.tick
      end

      assert_match(/unhandled exception in .*#{leaving}#on_unmount: Thaum::EmitFromDecreeError/, err)
      refute(app.log.any? { |entry| entry.last.is_a?(ChipGoneEvent) }, "ChipGoneEvent was delivered: #{app.log}")
      assert_decree_delivered_around_the_unmount(app.log, unmounted)
    end
  end

  # The panel's unmounts happen inside its on_decree, so they follow it at
  # once; the tail, its sibling, may come before or after it; the Overlay
  # comes after the App's whole tree.
  def assert_decree_delivered_around_the_unmount(log, unmounted)
    panel_run = [%i[decree panel], *unmounted]
    at = log.index(%i[decree panel])

    assert_equal panel_run, log[at, panel_run.size]
    rest = log.take(at) + log.drop(at + panel_run.size)

    assert_equal [%i[decree tail], %i[decree overlaid]], rest
    assert_equal %i[decree overlaid], log.last
  end

  def test_an_event_emitted_from_on_unmount_caused_by_an_on_decree_is_logged_not_delivered
    app = TagsApp.new { |tag, log| TagChip.new(tag, log) }

    assert_emit_from_unmount_during_decree_is_logged_not_delivered(app, leaving: "TagChip",
                                                                        unmounted: [%i[unmount rust]])
  end

  def test_an_event_an_octagram_emits_from_its_own_on_unmount_caused_by_an_on_decree_is_logged_not_delivered
    app = TagsApp.new { |tag, log| TagBox.new(tag, log) }

    assert_emit_from_unmount_during_decree_is_logged_not_delivered(app, leaving: "TagBox",
                                                                        unmounted: [%i[unmount rust_chip],
                                                                                    %i[unmount rust]])
  end
end
