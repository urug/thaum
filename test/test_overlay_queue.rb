# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# summon, conclude and dismiss called while the App is busy (another stack
# change under way, a repartition pass running, a decree delivery under
# way) wait their turn, in order, and are checked again when they run.
class TestOverlayQueue < Minitest::Test
  # A focusable Sigil that logs its callbacks and runs optional hooks.
  class Field
    include Thaum::Sigil

    attr_accessor :hooks
    attr_reader :name

    def initialize(name, log)
      @name = name
      @log  = log
      @hooks = {}
    end

    def inspect = "#<Field #{@name}>"

    %i[on_mount on_unmount on_focus on_blur].each do |hook|
      define_method(hook) do
        @log << [hook.to_s.delete_prefix("on_").to_sym, @name]
        hooks[hook]&.call
      end
    end

    def on_decree(decree) = hooks[:on_decree]&.call(decree)

    def resets = @resets.to_i
    def reset_pointer_state = @resets = resets + 1
    def render(canvas:, theme:); end
  end

  class QueueApp
    include Thaum::App

    def change_decree(hash) = decree(hash)

    attr_reader :log, :a, :late
    attr_accessor :show_late

    def initialize
      @log = []
      @a = Field.new(:a, @log)
      @late = Field.new(:late, @log)
      @show_late = false
    end

    def partition
      vertical do
        region(height: 1) { @a }
        region(height: 1) { @show_late ? @late : nil }
        region(height: :fill) { nil }
      end
    end
  end

  class ListOverlay
    include Thaum::Overlay

    attr_reader :items
    attr_accessor :on_mount_hook

    def initialize(*items) = @items = items
    def inspect = "#<ListOverlay #{items.map(&:inspect).join(' ')}>"

    def partition
      list = items
      vertical do
        list.each { |item| region(height: 1) { item } }
        region(height: :fill) { nil }
      end
    end

    def on_mount = on_mount_hook&.call

    # Stands in for the user picking a value in the overlay: conclude is
    # private, so the overlay concludes itself through its own method.
    def answer(value) = conclude(value)
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 6, &)

  def field(app, name) = Field.new(name, app.log)

  def test_a_summon_from_the_on_blur_of_the_covered_sigil_opens_on_top_once_the_first_has_opened
    app = QueueApp.new
    harness(app) do |h|
      first = ListOverlay.new(field(app, :x))
      y = field(app, :y)
      second = ListOverlay.new(y)
      returned = []
      app.a.hooks[:on_blur] = -> { returned << app.summon(second) }
      app.log.clear
      app.summon(first)

      assert_equal [second], returned
      assert_equal [first, second], app.thaum_overlays
      assert_same y, h.focused
      assert_equal [%i[blur a], %i[mount x], %i[focus x], %i[blur x], %i[mount y], %i[focus y]], app.log
    end
  end

  def test_a_conclude_from_the_overlays_own_on_mount_runs_once_it_has_opened
    app = QueueApp.new
    harness(app) do |h|
      overlay = ListOverlay.new(field(app, :x))
      got = []
      overlay.on_mount_hook = -> { overlay.answer(:early) }
      app.log.clear
      app.summon(overlay) { |on| on.conclude { |v| got << v } }

      assert_equal [:early], got
      assert_empty app.thaum_overlays
      assert_same app.a, h.focused
      assert_equal [%i[blur a], %i[mount x], %i[focus x], %i[blur x], %i[unmount x], %i[focus a]], app.log
    end
  end

  def test_queued_changes_run_in_the_order_they_were_made
    app = QueueApp.new
    harness(app) do
      first  = ListOverlay.new(field(app, :x))
      second = ListOverlay.new(field(app, :y))
      third  = ListOverlay.new(field(app, :z))
      app.a.hooks[:on_blur] = lambda do
        app.summon(second)
        app.summon(third)
      end
      app.summon(first)

      assert_equal [first, second, third], app.thaum_overlays
    end
  end

  def test_a_queued_change_is_checked_again_when_it_runs
    app = QueueApp.new
    harness(app) do
      overlay = ListOverlay.new(field(app, :x))
      got = []
      overlay.on_mount_hook = lambda do
        overlay.answer(1)
        overlay.dismiss
      end
      app.summon(overlay) do |on|
        on.conclude { |v| got << v }
        on.dismiss  { got << :dismissed }
      end

      assert_equal [1], got
      # The dismiss finds the overlay already ended and touches nothing: its
      # Sigil is detached once.
      assert_equal 1, overlay.items.first.resets
    end
  end

  def test_a_summon_during_a_decree_delivery_waits_until_the_delivery_ends
    app = QueueApp.new
    harness(app) do |h|
      overlay = ListOverlay.new(field(app, :x))
      seen = []
      app.a.hooks[:on_decree] = lambda do |_decree|
        seen << app.summon(overlay)
        seen << app.thaum_overlays.size
      end
      app.change_decree(go: true)

      assert_equal [overlay, 0], seen
      assert_equal [overlay], app.thaum_overlays
      assert_same overlay.items.first, h.focused
    end
  end

  def test_a_summon_during_a_repartition_waits_until_the_repartition_has_finished
    app = QueueApp.new
    harness(app) do
      overlay = ListOverlay.new(field(app, :x))
      seen = []
      app.late.hooks[:on_mount] = lambda do
        app.summon(overlay)
        seen << app.thaum_overlays.size
      end
      app.show_late = true
      app.repartition

      assert_equal [0], seen
      assert_equal [overlay], app.thaum_overlays
    end
  end

  def test_a_dismissal_from_a_cascaded_handler_waits_for_the_cascade
    app = QueueApp.new
    harness(app) do
      got = []
      outer = app.summon(ListOverlay.new(field(app, :x))) { |on| on.dismiss { got << :outer } }
      bystander = app.summon(ListOverlay.new(field(app, :w))) { |on| on.dismiss { got << :bystander } }
      outer.summon(ListOverlay.new(field(app, :y))) do |on|
        on.dismiss do
          got << :child
          bystander.dismiss
          got << [:bystander_open, app.thaum_overlays.include?(bystander)]
        end
      end
      outer.dismiss

      assert_equal [:child, [:bystander_open, true], :outer, :bystander], got
      assert_empty app.thaum_overlays
    end
  end

  # --- an opener that left before its summon ran ---

  def test_a_summon_from_the_on_unmount_of_a_sigil_leaving_the_tree_opens_nothing
    app = QueueApp.new
    harness(app) do |h|
      app.show_late = true
      app.repartition
      app.late.hooks[:on_unmount] = -> { app.late.summon(ListOverlay.new(field(app, :x))) }
      app.show_late = false
      err = capture_io { app.repartition }.last

      assert_empty app.thaum_overlays
      assert_same app.a, h.focused
      assert_match(/ListOverlay was not opened: its opener .*Field left the tree/, err)
    end
  end

  def test_a_summon_from_the_on_unmount_of_an_ending_overlay_opens_nothing
    app = QueueApp.new
    harness(app) do |h|
      overlay = ListOverlay.new(field(app, :x))
      overlay.define_singleton_method(:on_unmount) { summon(ListOverlay.new(Field.new(:y, app.log))) }
      app.summon(overlay)
      capture_io { overlay.dismiss }

      assert_empty app.thaum_overlays
      assert_same app.a, h.focused
    end
  end

  def test_a_sigil_in_a_top_root_can_summon
    app = QueueApp.new
    harness(app) do
      app.thaum_open_top_root(ListOverlay.new(x = field(app, :x)))
      overlay = x.summon(ListOverlay.new(field(app, :y)))

      assert_equal [overlay], app.thaum_overlays
    end
  end

  def test_an_overlay_that_failed_to_open_is_left_out_of_the_app
    app = QueueApp.new
    harness(app) do
      broken = BrokenOverlay.new
      assert_raises(RuntimeError) { app.summon(broken) { |on| on.dismiss { nil } } }

      assert_nil broken.thaum_app
      assert_nil broken.thaum_handler_parent
      assert_empty app.instance_variable_get(:@thaum_overlay_openers)
      assert_empty app.instance_variable_get(:@thaum_overlay_outcomes)
    end
  end

  # --- focus while an overlay ends ---

  def test_a_focus_into_an_ending_overlay_is_ignored_and_the_keyboard_comes_back
    app = QueueApp.new
    harness(app) do |h|
      overlay = ListOverlay.new(x = field(app, :x), y = field(app, :y))
      app.summon(overlay)
      x.hooks[:on_blur] = -> { app.focus(y) }
      overlay.dismiss

      assert_same app.a, h.focused
      refute_includes app.log, %i[focus y]
    end
  end

  # --- focus into an overlay whose summon is waiting ---

  # Its entry focus is named, not left to the leaf order: the first item.
  class FirstItemOverlay < ListOverlay
    def initial_focus = items.first
  end

  # Summons `overlay` from a's on_decree and focuses y, its second item,
  # right away; returns what was focused just after.
  def focus_into_overlay_summoned_from_a_decree(app, h, overlay, y)
    focused_now = :unset
    app.a.hooks[:on_decree] = lambda do |_decree|
      app.summon(overlay)
      app.focus(y)
      focused_now = h.focused
    end
    app.log.clear
    app.change_decree(go: true)
    focused_now
  end

  def test_a_focus_into_an_overlay_summoned_during_a_decree_delivery_is_ignored
    app = QueueApp.new
    harness(app) do |h|
      overlay = FirstItemOverlay.new(x = field(app, :x), y = field(app, :y))
      focused_now = focus_into_overlay_summoned_from_a_decree(app, h, overlay, y)

      assert_same app.a, focused_now
      assert_equal [overlay], app.thaum_overlays
      assert_same x, h.focused
      refute_includes app.log, %i[focus y]
    end
  end

  def test_a_focus_into_a_reopening_overlay_summoned_during_a_decree_delivery_is_ignored
    app = QueueApp.new
    harness(app) do |h|
      overlay = FirstItemOverlay.new(x = field(app, :x), y = field(app, :y))
      app.summon(overlay)
      overlay.dismiss
      focused_now = focus_into_overlay_summoned_from_a_decree(app, h, overlay, y)

      assert_same app.a, focused_now
      assert_equal [overlay], app.thaum_overlays
      assert_same x, h.focused
      refute_includes app.log, %i[focus y]
    end
  end

  def test_a_focus_into_an_overlay_summoned_from_app_on_mount_is_ignored
    app = StartupApp.new
    overlay = FirstItemOverlay.new(x = Field.new(:x, app.log), y = Field.new(:y, app.log))
    app.startup_hook = lambda do |a|
      a.summon(overlay)
      a.focus(y)
    end
    harness(app) do |h|
      assert_equal [overlay], app.thaum_overlays
      assert_same x, h.focused
      refute_includes app.log, %i[focus y]
    end
  end

  # --- a Sigil removed while the overlay mounts ---

  def test_a_sigil_the_overlays_on_mount_removes_is_never_mounted
    app = QueueApp.new
    harness(app) do
      overlay = ListOverlay.new(field(app, :x), field(app, :y))
      overlay.on_mount_hook = lambda do
        overlay.items.pop
        overlay.repartition
      end
      app.summon(overlay)

      refute_includes app.log, %i[mount y]
    end
  end

  # Siblings' mount order is not promised, so whichever of x and y mounts
  # first removes the other.
  def test_a_sigil_an_earlier_sigils_on_mount_removes_is_never_mounted
    app = QueueApp.new
    harness(app) do
      overlay = ListOverlay.new(x = field(app, :x), y = field(app, :y))
      [[x, y], [y, x]].each do |sigil, other|
        sigil.hooks[:on_mount] = lambda do
          next unless overlay.items.include?(sigil)

          overlay.items.delete(other)
          overlay.repartition
        end
      end
      app.log.clear
      app.summon(overlay)

      mounts = app.log.select { |entry| entry.first == :mount }

      assert_equal [[:mount, overlay.items.first.name]], mounts
      assert_equal 1, overlay.items.size
    end
  end

  def test_a_sigil_removed_while_the_overlay_mounted_mounts_when_it_is_added_back
    app = QueueApp.new
    harness(app) do
      overlay = ListOverlay.new(field(app, :x), y = field(app, :y))
      overlay.on_mount_hook = lambda do
        overlay.items.pop
        overlay.repartition
      end
      app.summon(overlay)
      overlay.on_mount_hook = nil
      overlay.items << y
      app.log.clear
      overlay.repartition

      assert_equal [%i[mount y]], app.log
    end
  end

  # --- a queued change that raises ---

  # Its partition raises, so it never opens.
  class BrokenOverlay
    include Thaum::Overlay

    def partition = raise("broken")
  end

  # The dialog's Sigil summons from its on_unmount, so the summons are
  # queued while the dialog ends and run from its drain.
  def end_dialog_that_summons(app, *overlays)
    dialog = ListOverlay.new(x = field(app, :x))
    app.summon(dialog)
    x.hooks[:on_unmount] = -> { overlays.each { |o| app.summon(o) } }
    capture_io { dialog.dismiss }.last
  end

  def test_a_queued_summon_that_raises_is_logged_and_the_keyboard_still_comes_back
    app = QueueApp.new
    harness(app) do |h|
      err = end_dialog_that_summons(app, BrokenOverlay.new)

      assert_empty app.thaum_overlays
      assert_same app.a, h.focused
      assert_match(/unhandled exception in .*BrokenOverlay summon \(queued\): RuntimeError: broken/, err)
    end
  end

  def test_changes_queued_after_one_that_raises_still_run
    app = QueueApp.new
    harness(app) do |h|
      later = ListOverlay.new(y = field(app, :y))
      end_dialog_that_summons(app, BrokenOverlay.new, later)

      assert_equal [later], app.thaum_overlays
      assert_same y, h.focused
    end
  end

  # --- the App's first mount ---

  # Summons from App#on_mount, or from a node's on_mount during the first
  # mount walk.
  class StartupApp < QueueApp
    attr_accessor :startup_hook
    attr_reader :b

    def initialize
      super
      @b = Field.new(:b, @log)
    end

    def partition
      vertical do
        region(height: 1) { @a }
        region(height: 1) { @b }
        region(height: :fill) { nil }
      end
    end

    def on_mount = startup_hook&.call(self)
  end

  def test_a_summon_from_app_on_mount_opens_once_every_node_has_mounted
    app = StartupApp.new
    overlay = ListOverlay.new(Field.new(:x, app.log))
    app.startup_hook = ->(a) { a.summon(overlay) }
    harness(app) do |h|
      # The App mounts before its tree; a and b, siblings, in either order.
      assert_equal [%i[mount a], %i[mount b]], app.log.first(2).sort
      assert_equal [%i[mount x], %i[focus x]], app.log.drop(2)
      assert_same overlay.items.first, h.focused
    end
  end

  # Siblings' mount order is not promised, so whichever of a and b mounts
  # first summons, and the other is the later sibling it waits for.
  def test_a_summon_from_a_sigils_on_mount_at_startup_waits_for_its_later_siblings
    app = StartupApp.new
    overlay = ListOverlay.new(Field.new(:x, app.log))
    summoned = false
    [app.a, app.b].each do |sigil|
      sigil.hooks[:on_mount] = lambda do
        next if summoned

        summoned = true
        sigil.summon(overlay)
      end
    end
    harness(app) do
      first, later = app.log.first(2).map(&:last)

      assert_equal [[:mount, first], [:mount, later], %i[mount x], %i[focus x]], app.log
      assert_equal %i[a b], [first, later].sort
    end
  end

  def test_the_app_gets_its_initial_focus_when_an_overlay_summoned_at_startup_ends
    app = StartupApp.new
    overlay = ListOverlay.new(Field.new(:x, app.log))
    app.startup_hook = ->(a) { a.summon(overlay) }
    harness(app) do |h|
      overlay.dismiss

      assert_same app.a, h.focused
      assert_equal 1, app.log.count(%i[focus a])
    end
  end
end
