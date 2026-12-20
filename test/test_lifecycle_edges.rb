# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Mount, focus and overlay edge cases: focus chosen during startup, nodes
# that move between subtrees, nested plain Layouts, resize when partition
# raises, and an ending overlay's on_unmount that summons another.
class TestLifecycleEdges < Minitest::Test
  class Probe
    include Thaum::Sigil

    attr_reader :name

    def initialize(name, log)
      @name = name
      @log  = log
    end

    def on_mount   = @log << [:mount, @name]
    def on_unmount = @log << [:unmount, @name]
    def on_focus   = @log << [:focus, @name]
    def on_blur    = @log << [:blur, @name]
    def render(canvas:, theme:) = canvas.text(content: @name.to_s, fg: theme.fg)
  end

  # --- focus chosen in App#on_mount ---

  class FocusOnMount
    include Thaum::App

    attr_reader :log, :first, :second

    def initialize
      @log    = []
      @first  = Probe.new(:first, @log)
      @second = Probe.new(:second, @log)
    end

    def partition
      vertical do
        region(height: 1) { @first }
        region(height: 1) { @second }
      end
    end

    def on_mount = focus(@second)
  end

  def test_sigil_focused_in_app_on_mount_is_mounted_before_on_focus
    Thaum::Test::Harness.run(FocusOnMount.new) do |h|
      second = h.app.log.select { |(_, name)| name == :second }

      assert_equal [%i[mount second], %i[focus second]], second
      assert_equal :second, h.app.focused_sigil&.name
    end
  end

  class SummonOnMount
    include Thaum::App

    attr_reader :log, :first, :dialog

    def initialize
      @log    = []
      @first  = Probe.new(:first, @log)
      @dialog = TestSupport::PlacedOverlay.new(Probe.new(:dialog, @log), width: 10, height: 3)
    end

    def partition = vertical { region(height: 1) { @first } }
    def on_mount  = summon(@dialog)
  end

  def test_overlay_summoned_in_app_on_mount_keeps_initial_focus_for_its_end
    Thaum::Test::Harness.run(SummonOnMount.new) do |h|
      assert_equal :dialog, h.app.focused_sigil&.name, "the overlay holds the keyboard"
      refute_includes h.app.log, %i[focus first]

      h.app.dialog.dismiss

      assert_equal :first, h.app.focused_sigil&.name
      assert_equal([%i[focus first]], h.app.log.select { |(hook, name)| hook == :focus && name == :first })
    end
  end

  # --- a node moving between sibling Octagrams ---

  class Bin
    include Thaum::Octagram

    attr_reader :items

    def initialize(items) = (@items = items)

    def partition
      vertical { @items.each { |s| region(height: 1) { s } } }
    end
  end

  class TwoBins
    include Thaum::App

    attr_reader :log, :left, :right, :mover

    def initialize
      @log   = []
      @mover = Probe.new(:mover, @log)
      @left  = Bin.new([@mover])
      @right = Bin.new([Probe.new(:anchor, @log)])
    end

    def partition
      horizontal do
        region(width: 10) { @left }
        region(width: 10) { @right }
      end
    end
  end

  def test_sigil_moved_to_a_sibling_octagram_stays_attached
    Thaum::Test::Harness.run(TwoBins.new) do |h|
      app = h.app
      app.log.clear
      app.right.items << app.mover
      app.right.repartition
      app.left.items.delete(app.mover)
      app.left.repartition

      refute_includes app.log, %i[unmount mover]
      assert_same app, app.mover.thaum_app
      assert app.mover.thaum_mounted
      assert_same app.right, app.mover.thaum_handler_parent
    end
  end

  # --- a plain Layout inside a removed Octagram ---

  class Inner
    include Thaum::Layout

    def initialize(log)
      @log = log
      @gen = 0
    end

    def partition
      @gen += 1
      vertical { region(height: 1) { Probe.new(:"inner#{@gen}", @log) } }
    end
  end

  class Shell
    include Thaum::Octagram

    attr_reader :inner

    def initialize(log) = (@inner = Inner.new(log))
    def partition = vertical { region(height: :fill) { @inner } }
  end

  class ShellApp
    include Thaum::App

    attr_reader :log, :shell
    attr_accessor :show_shell

    def initialize
      @log        = []
      @shell      = Shell.new(@log)
      @show_shell = true
    end

    def partition
      vertical do
        region(height: 1) { Probe.new(:top, @log) }
        region(height: :fill) { @shell } if @show_shell
      end
    end
  end

  def test_plain_layout_inside_a_removed_octagram_does_not_repartition
    Thaum::Test::Harness.run(ShellApp.new) do |h|
      app = h.app
      app.show_shell = false
      app.repartition
      app.log.clear

      app.shell.inner.repartition

      assert_empty app.log, "a detached Layout must not mount Sigils outside the tree"
    end
  end

  def test_plain_layout_repartition_inside_an_octagram_reindexes_the_app
    Thaum::Test::Harness.run(ShellApp.new) do |h|
      app = h.app
      app.shell.inner.repartition

      names = app.thaum_leaf_sigils.map(&:name)

      assert_equal %i[top inner2], names
      assert_same app, app.thaum_leaf_sigils.last.thaum_app
      assert_same app.shell, app.thaum_leaf_sigils.last.thaum_handler_parent, "emits go to the enclosing Octagram"
    end
  end

  # --- resize when App#partition raises ---

  class FlakyApp
    include Thaum::App

    attr_accessor :fail

    def partition
      raise "boom" if @fail

      vertical { region(height: 1) { @label ||= Thaum::Text.new(content: "x") } }
    end
  end

  class CenteredText
    include Thaum::Overlay

    attr_reader :text

    def initialize = (@text = Thaum::Text.new(content: "m"))
    def partition = centered(width: 40, height: 10) { @text }
  end

  def test_centered_overlay_follows_resize_when_app_partition_raises
    Thaum::Test::Harness.run(FlakyApp.new, cols: 200, rows: 60) do |h|
      app = h.app
      overlay = CenteredText.new
      app.summon(overlay)
      app.fail = true
      capture_io { h.resize(80, 24) }

      assert_equal Thaum::Rect.new(x: 20, y: 7, width: 40, height: 10), overlay.text.rect
    end
  end

  # --- an ending overlay's on_unmount summoning another ---

  class Handoff
    include Thaum::Sigil

    def initialize(next_overlay) = (@next_overlay = next_overlay)
    def on_unmount = thaum_app.summon(@next_overlay)
  end

  class Toast
    include Thaum::Sigil

    def on_mount = every(1.0) { nil }
  end

  class BaseApp
    include Thaum::App

    attr_reader :log, :base

    def initialize
      @log  = []
      @base = Probe.new(:base, @log)
    end

    def partition = vertical { region(height: 1) { @base } }
  end

  def test_overlay_summoned_from_an_ending_overlays_on_unmount_stays_open
    Thaum::Test::Harness.run(BaseApp.new) do |h|
      app   = h.app
      toast = Toast.new
      second = TestSupport::PlacedOverlay.new(toast, width: 5)
      first = TestSupport::PlacedOverlay.new(Handoff.new(second), width: 5)
      app.summon(first)
      app.log.clear
      first.dismiss

      assert_equal [second], app.thaum_overlays
      assert_same app, toast.thaum_app
      assert_equal 1, toast.scheduler.count
      refute_includes app.log, %i[focus base]

      second.dismiss

      assert_same app.base, app.focused_sigil, "focus from before the first overlay comes back"
    end
  end
end
