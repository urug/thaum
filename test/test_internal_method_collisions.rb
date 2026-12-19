# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Users include App, Sigil, Octagram and Codex, so any method those mixins
# define shares a namespace with the user's own methods. A user helper that
# happens to share a framework-internal method's name replaces it with no
# error. The internals carry a thaum_ prefix so plain names stay the user's.
class TestInternalMethodCollisions < Minitest::Test
  class Probe
    include Thaum::Sigil

    def initialize(log) = @log = log
    def on_mount = @log << :sigil_mounted
    def render(canvas:, theme:) = nil
  end

  # An App with its own mount_node helper, which used to replace the one
  # that mounts each Sigil: the Sigil's on_mount never fired.
  class MountNodeApp
    include Thaum::App

    attr_reader :log

    def initialize
      @log = []
      @probe = Probe.new(@log)
    end

    def partition = vertical { region(height: 1) { @probe } }
    def mount_node(node) = @log << [:user_mount_node, node.class]
  end

  def test_an_apps_own_mount_node_does_not_stop_sigils_mounting
    Thaum::Test::Harness.run(MountNodeApp.new) do |h|
      assert_equal [:sigil_mounted], h.app.log
    end
  end

  # A Sigil with its own advance_timers helper, which used to replace the
  # one tick dispatch calls: its every timer never fired.
  class TimerSigil
    include Thaum::Sigil

    attr_reader :ticks, :advanced

    def initialize = @ticks = 0
    def on_mount = every(0.1) { @ticks += 1 }
    def advance_timers(_delta) = (@advanced = true)
    def render(canvas:, theme:) = nil
  end

  class TimerApp
    include Thaum::App

    attr_reader :sigil

    def initialize = @sigil = TimerSigil.new
    def partition = vertical { region(height: 1) { @sigil } }
  end

  def test_a_sigils_own_advance_timers_does_not_stop_its_timers
    Thaum::Test::Harness.run(TimerApp.new) do |h|
      h.tick(delta: 0.1)

      assert_equal 1, h.app.sigil.ticks
      assert_nil h.app.sigil.advanced
    end
  end
end
