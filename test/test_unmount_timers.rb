# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# A node's timers belong to its time in the tree: leaving the tree (by
# repartition or hide_modal) cancels them, so a remount that schedules again
# in on_mount starts from one timer, not one per past mount.
class TestUnmountTimers < Minitest::Test
  class Blinker
    include Thaum::Sigil

    attr_reader :fires

    def initialize = (@fires = 0)
    def on_mount = every(1.0) { @fires += 1 }
    def render(canvas:, theme:) = canvas.text(content: "*", fg: theme.fg)
  end

  class Toggling
    include Thaum::App

    attr_reader :spinner, :blinker

    def initialize
      @spinner = Thaum::Spinner.new
      @blinker = Blinker.new
      @shown   = true
    end

    def partition
      vertical do
        region(height: 1) { Thaum::Text.new(content: "top") }
        if @shown
          region(height: 1) { @spinner }
          region(height: 1) { @blinker }
        end
      end
    end

    def toggle!
      @shown = !@shown
      repartition
    end
  end

  def test_hide_show_cycles_leave_one_spinner_timer
    Thaum::Test::Harness.run(Toggling.new) do |h|
      5.times do
        h.app.toggle!
        h.tick
        h.app.toggle!
        h.tick
      end

      assert_equal 1, h.app.spinner.scheduler.count
    end
  end

  def test_unmount_cancels_timers_immediately
    Thaum::Test::Harness.run(Toggling.new) do |h|
      h.app.toggle!

      assert_equal 0, h.app.spinner.scheduler.count
      assert_equal 0, h.app.blinker.scheduler.count
    end
  end

  def test_remounted_timer_does_not_resume_alongside_the_new_one
    Thaum::Test::Harness.run(Toggling.new) do |h|
      h.tick(delta: 0.5)
      h.app.toggle!
      h.app.toggle!
      h.tick(delta: 0.5) # the pre-unmount timer would fire here
      h.tick(delta: 0.5) # the fresh timer fires here

      assert_equal 1, h.app.blinker.fires
    end
  end

  class RaisingBlinker < Blinker
    def on_unmount = raise("boom unmount")
  end

  # Builds a fresh RaisingBlinker on every partition, so a resize unmounts
  # the previous one.
  class ResizingApp
    include Thaum::App

    attr_reader :built

    def partition
      (@built ||= []) << RaisingBlinker.new
      vertical { region(height: 1) { @built.last } }
    end
  end

  def test_resize_cancels_the_dropped_node_timers_even_when_on_unmount_raises
    Thaum::Test::Harness.run(ResizingApp.new, cols: 20, rows: 3) do |h|
      _, err = capture_io { h.resize(30, 4) }

      assert_match(/boom unmount/, err)
      dropped, current = h.app.built
      assert_equal 0, dropped.scheduler.count
      assert_equal 1, current.scheduler.count
    end
  end

  class ModalApp
    include Thaum::App

    def partition = vertical { region(height: 1) { Thaum::Text.new(content: "base") } }
  end

  def test_hide_modal_cancels_the_modal_timers
    Thaum::Test::Harness.run(ModalApp.new) do |h|
      blinker = Blinker.new
      h.app.show_modal(sigil: blinker, width: 5, height: 1)
      h.app.hide_modal

      assert_equal 0, blinker.scheduler.count
    end
  end

  def test_replacing_a_modal_cancels_the_outgoing_modal_timers
    Thaum::Test::Harness.run(ModalApp.new) do |h|
      first = Blinker.new
      h.app.show_modal(sigil: first, width: 5, height: 1)
      h.app.show_modal(sigil: Blinker.new, width: 5, height: 1)

      assert_equal 0, first.scheduler.count
    end
  end
end
