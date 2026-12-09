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

      leaf = h.app.leaf_sigils.first
      assert_same h.app, leaf.thaum_app
    end
  end

  def test_focus_does_not_stay_on_a_detached_sigil_after_resize
    Thaum::Test::Harness.run(FreshApp.new, cols: 20, rows: 3) do |h|
      old = h.focused
      h.resize(30, 4)

      refute_same old, h.focused
      assert_same h.app.leaf_sigils.first, h.focused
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

      assert_same probe, h.app.leaf_sigils.first
      assert_same probe, h.focused
      assert_equal [1, 0], [probe.mounts, probe.unmounts]
      assert_equal 25, probe.rect.width
    end
  end
end
