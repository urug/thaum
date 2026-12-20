# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# A resize re-runs the App's partition. It must go through the same
# mount/unmount/wiring bookkeeping as App#repartition, so Sigils built fresh
# inside `partition` (the Thaum.app quick-start style) are live after a resize.
class TestResize < Minitest::Test
  class Probe
    include Thaum::Sigil

    attr_reader :mounts, :unmounts

    def initialize
      super
      @mounts = 0
      @unmounts = 0
    end

    def focusable? = true
    def on_mount   = (@mounts += 1)
    def on_unmount = (@unmounts += 1)
  end

  # Builds a new Sigil on every partition call.
  class FreshApp
    include Thaum::App

    def partition
      vertical { region(height: :fill) { Thaum::TextInput.new } }
    end
  end

  # Builds the same Sigil once and returns it on every partition call.
  class RetainedApp
    include Thaum::App

    attr_reader :probe

    def partition
      vertical { region(height: :fill) { @probe ||= Probe.new } }
    end
  end

  # Builds a new Probe on every partition call, keeping a history.
  class FreshProbeApp
    include Thaum::App

    attr_reader :built

    def partition
      (@built ||= []) << Probe.new
      vertical { region(height: :fill) { @built.last } }
    end
  end

  def test_fresh_sigil_is_wired_to_the_app_after_resize
    Thaum::Test::Harness.run(FreshApp.new, cols: 20, rows: 3) do |h|
      h.resize(30, 4)

      leaf = h.app.thaum_leaf_sigils.first
      assert_same h.app, leaf.thaum_app
    end
  end

  def test_focus_does_not_stay_on_a_detached_sigil_after_resize
    Thaum::Test::Harness.run(FreshApp.new, cols: 20, rows: 3) do |h|
      old = h.focused
      h.resize(30, 4)

      refute_same old, h.focused
      assert_same h.app.thaum_leaf_sigils.first, h.focused
      h.type("x")
      assert_equal "", old.value
      assert_equal "x", h.focused.value
    end
  end

  def test_resize_unmounts_replaced_sigils_and_mounts_new_ones
    Thaum::Test::Harness.run(FreshProbeApp.new, cols: 20, rows: 3) do |h|
      h.resize(30, 4)

      first, second = h.app.built
      assert_equal [1, 1], [first.mounts, first.unmounts]
      assert_equal [1, 0], [second.mounts, second.unmounts]
    end
  end

  def test_resize_keeps_a_retained_sigil_mounted_without_churn
    Thaum::Test::Harness.run(RetainedApp.new, cols: 20, rows: 3) do |h|
      probe = h.app.probe
      h.resize(30, 4)
      h.resize(25, 5)

      assert_same probe, h.app.thaum_leaf_sigils.first
      assert_same probe, h.focused
      assert_equal [1, 0], [probe.mounts, probe.unmounts]
      assert_equal 25, probe.rect.width
    end
  end

  # --- A raising lifecycle callback must not skip the rest of the resize ---

  # Raises from the named callback.
  class Boom
    include Thaum::Sigil

    def initialize(hook)
      super()
      @hook = hook
    end

    def on_mount   = (@hook == :mount ? raise("boom mount") : nil)
    def on_unmount = (@hook == :unmount ? raise("boom unmount") : nil)
    def on_blur    = (@hook == :blur ? raise("boom blur") : nil)
  end

  # Builds a Boom plus a TextInput fresh on every partition call.
  class BoomApp
    include Thaum::App

    def initialize(hook) = (@hook = hook)

    def partition
      vertical do
        region(height: 1) { Boom.new(@hook) }
        region(height: :fill) { Thaum::TextInput.new }
      end
    end

    def initial_focus = thaum_leaf_sigils.last
  end

  %i[unmount mount].each do |hook|
    define_method(:"test_raising_on_#{hook}_does_not_skip_wiring_or_refocus") do
      # Mount fires at start too, so capture around the whole run.
      _, err = capture_io do
        Thaum::Test::Harness.run(BoomApp.new(hook), cols: 20, rows: 3) do |h|
          h.resize(30, 4)

          input = h.app.thaum_leaf_sigils.last
          assert_same h.app, input.thaum_app
          assert_same input, h.focused
        end
      end
      assert_match(/boom #{hook}/, err)
    end
  end

  def test_raising_on_blur_does_not_skip_wiring_or_refocus
    app = BoomApp.new(:blur)
    def app.initial_focus = thaum_leaf_sigils.first

    Thaum::Test::Harness.run(app, cols: 20, rows: 3) do |h|
      _, err = capture_io { h.resize(30, 4) }

      assert_match(/boom blur/, err)
      assert_same h.app, h.app.thaum_leaf_sigils.last.thaum_app
      assert_same h.app.thaum_leaf_sigils.first, h.focused
    end
  end

  # --- Focus position survives a resize that rebuilds every Sigil ---

  # Three TextInputs, built fresh on every partition. When wide, a Button
  # comes first, so the structure differs from the narrow layout.
  class FormApp
    include Thaum::App

    def partition
      vertical do
        region(height: 1) { Thaum::Button.new(label: "go") } if rect.width > 50
        3.times { region(height: 1) { Thaum::TextInput.new } }
      end
    end
  end

  def test_focus_keeps_its_position_when_resize_rebuilds_the_same_structure
    Thaum::Test::Harness.run(FormApp.new, cols: 20, rows: 6) do |h|
      h.key(:tab).key(:tab)
      assert_same h.app.thaum_leaf_sigils[2], h.focused

      h.resize(30, 6)

      assert_same h.app.thaum_leaf_sigils[2], h.focused
    end
  end

  def test_focus_falls_back_to_first_when_resize_changes_the_structure
    Thaum::Test::Harness.run(FormApp.new, cols: 20, rows: 6) do |h|
      h.key(:tab).key(:tab)

      h.resize(60, 6)

      assert_instance_of Thaum::Button, h.focused
    end
  end

  # --- Resize revalidates focus_order, after the bookkeeping is done ---

  # Adds a second focusable Sigil when wide, but focus_order omits it.
  class StaleOrderApp
    include Thaum::App

    attr_reader :wide

    def partition
      vertical do
        region(height: 1) { @narrow ||= Probe.new }
        region(height: 1) { @wide ||= Probe.new } if rect.width > 50
      end
    end

    def focus_order = [@narrow]
  end

  def test_resize_reports_a_stale_focus_order_after_mounting
    Thaum::Test::Harness.run(StaleOrderApp.new, cols: 20, rows: 3) do |h|
      _, err = capture_io { h.resize(60, 3) }

      assert_match(/FocusOrderError/, err)
      assert_same h.app, h.app.wide.thaum_app
      assert_equal 1, h.app.wide.mounts
    end
  end

  # --- Resize with an overlay open ---

  def test_resize_under_an_overlay_repairs_the_focus_the_app_gets_back
    Thaum::Test::Harness.run(FreshApp.new, cols: 20, rows: 6) do |h|
      old = h.focused
      overlay = TestSupport::PlacedOverlay.new(Probe.new, width: 10, height: 3)
      h.app.summon(overlay)

      h.resize(30, 6)
      overlay.dismiss

      refute_same old, h.focused
      assert_same h.app.thaum_leaf_sigils.first, h.focused
    end
  end

  # --- Resize with an Octagram rebuilt on every partition ---

  class Panel
    include Thaum::Octagram

    attr_reader :probe, :mounts, :unmounts

    def initialize
      @mounts = 0
      @unmounts = 0
      @probe = Probe.new
    end

    def on_mount   = (@mounts += 1)
    def on_unmount = (@unmounts += 1)

    def partition
      vertical { region(height: :fill) { @probe } }
    end
  end

  class FreshPanelApp
    include Thaum::App

    attr_reader :panels

    def partition
      (@panels ||= []) << Panel.new
      vertical { region(height: :fill) { @panels.last } }
    end
  end

  def test_resize_remounts_a_rebuilt_octagram_and_wires_its_children
    Thaum::Test::Harness.run(FreshPanelApp.new, cols: 20, rows: 3) do |h|
      h.resize(30, 4)

      first, second = h.app.panels
      assert_equal [1, 1], [first.mounts, first.unmounts]
      assert_equal [1, 0], [second.mounts, second.unmounts]
      assert_same second, second.probe.thaum_handler_parent
      assert_same h.app, second.probe.thaum_app
      assert_same second.probe, h.focused
    end
  end
  # --- A raising partition keeps the previous tree ---

  # Builds a fresh TextInput on every partition, but raises when narrow.
  class FragileApp
    include Thaum::App

    def partition
      raise "too narrow" if rect.width < 25

      vertical { region(height: :fill) { Thaum::TextInput.new } }
    end
  end

  def test_raising_partition_on_resize_keeps_the_previous_tree_and_focus
    Thaum::Test::Harness.run(FragileApp.new, cols: 30, rows: 3) do |h|
      old = h.focused
      h.type("a")

      _, err = capture_io { h.resize(20, 3) }

      assert_equal 1, err.scan("too narrow").size
      assert_equal [old], h.app.thaum_leaf_sigils
      assert_equal [old], h.app.thaum_subtree_leaves
      assert_same old, h.focused
      h.type("b")
      assert_equal "ab", old.value
      assert_includes h.text, "ab"
    end
  end

  def test_next_good_resize_recovers_after_a_raising_partition
    Thaum::Test::Harness.run(FragileApp.new, cols: 30, rows: 3) do |h|
      old = h.focused
      capture_io { h.resize(20, 3) }
      assert_equal [old], h.app.thaum_leaf_sigils

      h.resize(40, 3)

      refute_same old, h.focused
      assert_same h.app.thaum_leaf_sigils.first, h.focused
      assert_same h.app, h.focused.thaum_app
    end
  end

  # An inset Octagram whose partition raises on demand.
  class FragileInsetOctagram
    include Thaum::Octagram

    attr_accessor :broken
    attr_reader :leaf

    def initialize
      super
      @leaf = Probe.new
    end

    def partition
      raise "boom partition" if broken

      vertical { region(height: :fill) { @leaf } }
    end

    def partition_inset = { top: 1, bottom: 1, left: 1, right: 1 }
  end

  class InsetApp
    include Thaum::App

    attr_reader :oct

    def partition
      vertical { region(height: :fill) { @oct ||= FragileInsetOctagram.new } }
    end
  end

  def test_raising_octagram_partition_does_not_compound_the_inset
    Thaum::Test::Harness.run(InsetApp.new, cols: 10, rows: 5) do |h|
      oct = h.app.oct
      outer = Thaum::Rect.new(x: 0, y: 0, width: 10, height: 5)

      oct.broken = true
      _, err = capture_io { oct.repartition }
      assert_match(/boom partition/, err)
      assert_equal outer, oct.rect

      oct.broken = false
      oct.repartition
      assert_equal outer, oct.rect
      assert_equal Thaum::Rect.new(x: 1, y: 1, width: 8, height: 3), oct.leaf.rect
    end
  end
  # --- After a failed resize the App still tracks the terminal size ---

  # Raises when narrow until told to cope.
  class CopingApp
    include Thaum::App

    attr_accessor :coping
    attr_reader :input

    def partition
      raise "too narrow" if rect.width < 25 && !coping

      vertical { region(height: :fill) { @input ||= Thaum::TextInput.new } }
    end
  end

  def test_plain_repartition_after_a_failed_resize_uses_the_new_terminal_size
    app = CopingApp.new
    Thaum::Test::Harness.run(app, cols: 30, rows: 3) do |h|
      capture_io { h.resize(20, 3) }

      app.coping = true
      app.repartition

      assert_equal Thaum::Rect.new(x: 0, y: 0, width: 20, height: 3), app.input.rect
    end
  end

  # --- A failed partition drops the repartitions requested during it ---

  class CountingOctagram
    include Thaum::Octagram

    attr_reader :passes

    def partition
      @passes = (@passes || 0) + 1
      vertical { region(height: :fill) { @leaf ||= Probe.new } }
    end
  end

  class RequestThenRaiseApp
    include Thaum::App

    attr_accessor :broken
    attr_reader :inner

    def initialize = (@inner = CountingOctagram.new)

    def partition
      if broken
        @inner.repartition # deferred: a pass is running
        raise "boom"
      end
      vertical { region(height: :fill) { @inner } }
    end
  end

  def test_repartitions_requested_by_a_raising_partition_are_not_replayed
    app = RequestThenRaiseApp.new
    Thaum::Test::Harness.run(app, cols: 20, rows: 3) do
      before = app.inner.passes
      app.broken = true

      _, err = capture_io { app.repartition }

      assert_match(/boom/, err)
      assert_equal before, app.inner.passes
      assert_empty app.instance_variable_get(:@deferred_repartitions)
    end
  end

  # --- Restore paths that only matter for reused nodes ---

  # A memoized Sigil fills the width; a later sibling raises on demand.
  class ReusedLeafApp
    include Thaum::App

    attr_accessor :broken
    attr_reader :probe

    def partition
      horizontal do
        region(width: :fill) { @probe ||= Probe.new }
        region(width: 1) { broken ? raise("boom") : (@tail ||= Probe.new) }
      end
    end
  end

  def test_failed_resize_restores_the_rect_of_a_sigil_it_placed_again
    app = ReusedLeafApp.new
    Thaum::Test::Harness.run(app, cols: 30, rows: 3) do |h|
      old_rect = app.probe.rect
      app.broken = true

      capture_io { h.resize(50, 3) }

      assert_equal old_rect, app.probe.rect
    end
  end

  def test_run_partition_that_raises_restores_the_previous_tree
    app = ReusedLeafApp.new
    rect = Thaum::Rect.new(x: 0, y: 0, width: 30, height: 3)
    leaves = app.thaum_run_partition(rect:)
    app.broken = true

    assert_raises(RuntimeError) { app.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 50, height: 3)) }

    assert_same leaves, app.thaum_leaf_sigils
    assert_equal leaves, app.thaum_subtree_leaves
    assert_equal rect, app.rect
    assert_equal leaves, app.thaum_subtree_children
  end
end
