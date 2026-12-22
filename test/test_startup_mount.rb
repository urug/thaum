# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require "support/mount_nesting"

# Startup mounts each node in the tree exactly once, even when App#on_mount
# repartitions (which mounts the new Sigils itself), and a focus chosen in
# App#on_mount survives start. Mounting goes from the outside in: the App
# mounts before anything in its tree, and an Octagram before everything
# inside it.
class TestStartupMount < Minitest::Test
  include MountNesting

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

  # Builds Probe :p1 on the first partition; App#on_mount swaps in :p2 and
  # a Spinner and repartitions.
  class RepartitionOnMount
    include Thaum::App

    attr_reader :log, :spinner

    def initialize
      @log     = []
      @current = Probe.new(:p1, @log)
    end

    def partition
      vertical do
        region(height: 1) { @current }
        region(height: 1) { @spinner } if @spinner
      end
    end

    def on_mount
      @current = Probe.new(:p2, @log)
      @spinner = Thaum::Spinner.new
      repartition
    end
  end

  def test_repartition_in_app_on_mount_mounts_each_sigil_once
    Thaum::Test::Harness.run(RepartitionOnMount.new) do |h|
      mounts = h.app.log.select { |(hook, _)| %i[mount unmount].include?(hook) }

      assert_equal [%i[mount p2]], mounts
    end
  end

  def test_repartition_in_app_on_mount_leaves_one_spinner_timer
    Thaum::Test::Harness.run(RepartitionOnMount.new) do |h|
      assert_equal 1, h.app.spinner.scheduler.count
    end
  end

  # Two focusable Probes; App#on_mount focuses the second.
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

  def test_focus_set_in_app_on_mount_survives_start
    Thaum::Test::Harness.run(FocusOnMount.new) do |h|
      assert_equal :second, h.app.focused_sigil&.name
      focus_calls = h.app.log.select { |(hook, _)| %i[focus blur].include?(hook) }

      assert_equal [%i[focus second]], focus_calls
    end
  end

  # A Section (Octagram) holding a FormPanel (Octagram) and its fields,
  # beside a plain Sigil.
  class FormApp
    include Thaum::App

    attr_reader :log, :section

    def initialize
      @log     = []
      @section = MountNesting::Section.new(:section, @log)
      @aside   = Probe.new(:aside, @log)
    end

    def on_mount = @log << %i[mount app]

    def partition
      section = @section
      aside   = @aside
      vertical do
        region(height: 2) { section }
        region(height: 1) { aside }
      end
    end
  end

  def test_app_mounts_before_anything_in_its_tree
    Thaum::Test::Harness.run(FormApp.new) do |h|
      assert_mounts_inside(h.app.log, outer: :app, inner: [*section_names(h.app.section), :aside])
    end
  end

  def test_octagrams_mount_before_everything_inside_them_at_startup
    Thaum::Test::Harness.run(FormApp.new) do |h|
      assert_section_mounted_outside_in(h.app.log, h.app.section)
    end
  end
end
