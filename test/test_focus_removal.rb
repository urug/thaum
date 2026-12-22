# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Repartitioning away the focused Sigil must not leave focus (and typed
# keys) on a Sigil that is no longer in the tree.
class TestFocusRemoval < Minitest::Test
  # Focusable Sigil that records its lifecycle and the keys it receives.
  class Probe
    include Thaum::Sigil

    attr_reader :name, :log, :keys

    def initialize(name, log)
      @name = name
      @log  = log
      @keys = +""
    end

    def on_key(event)    = (@keys << event.key)
    def on_mount         = (@log << [:mount, @name])
    def on_focus         = (@log << [:focus, @name, !thaum_app.nil?])
    def on_blur          = (@log << [:blur, @name])
    def on_unmount       = (@log << [:unmount, @name])
    def inspect          = "#<Probe #{@name}>"
  end

  # Three probes in a column; any of them can be hidden by name.
  class ListApp
    include Thaum::App

    attr_reader :log, :a, :b, :c, :hidden

    def initialize
      @log    = []
      @a      = Probe.new(:a, @log)
      @b      = Probe.new(:b, @log)
      @c      = Probe.new(:c, @log)
      @hidden = []
    end

    def hide(*names)
      @hidden = names
      repartition
    end

    # Replace every probe with a fresh one, as a partition that builds new
    # Sigils each time would.
    def replace_all
      @fresh = Probe.new(:fresh, @log)
      repartition
    end

    def partition
      return vertical { region(height: :fill) { @fresh } } if @fresh

      vertical do
        [@a, @b, @c].each do |probe|
          region(height: 1) { probe } unless @hidden.include?(probe.name)
        end
      end
    end

    def on_key(_event); end
  end

  def test_removing_the_focused_sigil_moves_focus_to_the_next_survivor
    app = ListApp.new

    Thaum::Test::Harness.run(app, cols: 10, rows: 3) do |h|
      assert_same app.a, h.focused

      app.log.clear
      app.hide(:a)

      assert_same app.b, h.focused
      h.type("z")

      assert_equal "", app.a.keys, "removed sigil must not receive keys"
      assert_equal "z", app.b.keys
      assert_equal [%i[blur a], %i[unmount a], [:focus, :b, true]], app.log
    end
  end

  def test_removing_the_last_focused_sigil_in_order_wraps_to_the_first_survivor
    app = ListApp.new

    Thaum::Test::Harness.run(app, cols: 10, rows: 3) do |h|
      app.focus(app.c)
      app.hide(:c)

      assert_same app.a, h.focused
    end
  end

  def test_removing_every_focusable_sigil_clears_focus
    app = ListApp.new

    Thaum::Test::Harness.run(app, cols: 10, rows: 3) do |h|
      app.log.clear
      app.hide(:a, :b, :c)

      assert_nil h.focused
      assert_includes app.log, %i[blur a]
      h.type("z")

      assert_equal "", app.a.keys
    end
  end

  def test_removing_an_unfocused_sigil_leaves_focus_alone
    app = ListApp.new

    Thaum::Test::Harness.run(app, cols: 10, rows: 3) do |h|
      app.log.clear
      app.hide(:b)

      assert_same app.a, h.focused
      assert_equal [%i[unmount b]], app.log
    end
  end

  def test_focus_falling_back_to_a_new_sigil_waits_until_it_is_mounted
    app = ListApp.new

    Thaum::Test::Harness.run(app, cols: 10, rows: 3) do |h|
      app.log.clear
      app.replace_all

      assert_equal "fresh", h.focused.name.to_s
      assert_equal [%i[blur a], %i[unmount a], %i[unmount b], %i[unmount c],
                    %i[mount fresh], [:focus, :fresh, true]], app.log
    end
  end

  def test_focus_remembered_under_an_overlay_is_not_restored_to_a_removed_sigil
    app = ListApp.new

    Thaum::Test::Harness.run(app, cols: 10, rows: 3) do |h|
      overlay = TestSupport::PlacedOverlay.new(Probe.new(:in_overlay, []), width: 4)
      app.summon(overlay)
      app.hide(:a)
      overlay.dismiss

      assert_same app.b, h.focused
    end
  end
end
