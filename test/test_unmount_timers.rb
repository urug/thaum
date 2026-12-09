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

    attr_reader :button, :blinker

    def initialize
      @button  = Thaum::Button.new(label: "OK")
      @blinker = Blinker.new
      @shown   = true
    end

    def partition
      vertical do
        region(height: 1) { Thaum::Text.new(content: "top") }
        if @shown
          region(height: 1) { @button }
          region(height: 1) { @blinker }
        end
      end
    end

    def toggle!
      @shown = !@shown
      repartition
    end
  end

  def test_hide_show_cycles_leave_one_button_timer
    Thaum::Test::Harness.run(Toggling.new) do |h|
      5.times do
        h.app.toggle!
        h.tick
        h.app.toggle!
        h.tick
      end

      assert_equal 1, h.app.button.scheduler.count
    end
  end

  def test_unmount_cancels_timers_immediately
    Thaum::Test::Harness.run(Toggling.new) do |h|
      h.app.toggle!

      assert_equal 0, h.app.button.scheduler.count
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
