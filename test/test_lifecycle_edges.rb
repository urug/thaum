# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Mount, focus and modal edge cases: focus chosen during startup, nodes that
# move between subtrees, nested plain Layouts, resize when partition
# raises, and a modal's on_unmount that opens another modal.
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

  class ModalOnMount
    include Thaum::App

    attr_reader :log, :first, :dialog

    def initialize
      @log    = []
      @first  = Probe.new(:first, @log)
      @dialog = Probe.new(:dialog, @log)
    end

    def partition = vertical { region(height: 1) { @first } }
    def on_mount  = show_modal(sigil: @dialog, width: 10, height: 3)
  end

  def test_modal_opened_in_app_on_mount_keeps_initial_focus_for_hide
    Thaum::Test::Harness.run(ModalOnMount.new) do |h|
      assert_nil h.app.focused_sigil, "nothing under the modal is focused"
      refute_includes h.app.log, %i[focus first]

      h.app.hide_modal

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

  def test_centered_modal_follows_resize_when_partition_raises
    Thaum::Test::Harness.run(FlakyApp.new, cols: 200, rows: 60) do |h|
      app = h.app
      app.show_modal(sigil: Thaum::Text.new(content: "m"), width: 40, height: 10)
      app.fail = true
      capture_io { h.resize(80, 24) }

      assert_equal Thaum::Rect.new(x: 20, y: 7, width: 40, height: 10), app.thaum_modal_rect
    end
  end

  # --- a modal's on_unmount opening another modal ---

  class Handoff
    include Thaum::Sigil

    def initialize(next_modal) = (@next_modal = next_modal)
    def on_unmount = thaum_app.show_modal(sigil: @next_modal, width: 5, height: 1)
  end

  class Toast
    include Thaum::Sigil

    def on_mount = every(1.0) { nil }
  end

  class ModalApp
    include Thaum::App

    attr_reader :log, :base

    def initialize
      @log  = []
      @base = Probe.new(:base, @log)
    end

    def partition = vertical { region(height: 1) { @base } }
  end

  def test_modal_opened_from_a_closing_modals_on_unmount_stays_shown
    Thaum::Test::Harness.run(ModalApp.new) do |h|
      app   = h.app
      toast = Toast.new
      app.show_modal(sigil: Handoff.new(toast), width: 5, height: 1)
      app.log.clear
      app.hide_modal

      assert_same toast, app.thaum_modal_sigil
      assert_same app, toast.thaum_app
      assert_equal 1, toast.scheduler.count
      assert_nil app.focused_sigil, "the new modal holds focus, not the Sigil under it"
      refute_includes app.log, %i[focus base]

      app.hide_modal

      assert_same app.base, app.focused_sigil, "focus from before the first modal comes back"
    end
  end
end
