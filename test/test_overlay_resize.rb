# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# A resize (or a resume) hands every open overlay the new screen rect and
# lays it out again, after the App.
class TestOverlayResize < Minitest::Test
  class Cell
    include Thaum::Sigil

    def initialize(name) = @name = name
    def inspect = "#<Cell #{@name}>"
    def render(canvas:, theme:); end
  end

  class ResizeApp
    include Thaum::App

    attr_reader :a, :log

    def initialize
      @log = []
      @a = Cell.new(:a)
    end

    def partition
      @log << :app
      a = @a
      wide = rect.nil? || rect.width >= 10
      vertical do
        region(height: 1) { wide ? a : nil }
        region(height: :fill) { nil }
      end
    end
  end

  # Its Sigil sits on the bottom row, so its rect follows the screen height.
  class FooterOverlay
    include Thaum::Overlay

    attr_reader :footer

    def initialize(log)
      @log = log
      @footer = Cell.new(:footer)
    end

    def partition
      @log << :overlay
      footer = @footer
      vertical do
        region(height: :fill) { nil }
        region(height: 1) { footer }
      end
    end
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 20, rows: 6, &)

  def test_a_resize_lays_each_overlay_out_at_the_new_screen_size_after_the_app
    app = ResizeApp.new
    harness(app) do |h|
      o = FooterOverlay.new(app.log)
      app.summon(o)
      app.log.clear
      h.resize(30, 9)

      assert_equal %i[app overlay], app.log
      assert_equal Thaum::Rect.new(x: 0, y: 0, width: 30, height: 9), o.rect
      assert_equal Thaum::Rect.new(x: 0, y: 8, width: 30, height: 1), o.footer.rect
    end
  end

  # Stands in for the real terminal across a suspend and resume.
  class ResumedTerminal
    def teardown; end
    def setup; end
    def size = [24, 7]
  end

  def test_resuming_lays_each_overlay_out_at_the_terminal_size
    app = ResizeApp.new
    harness(app) do
      o = FooterOverlay.new(app.log)
      app.summon(o)
      app.log.clear
      Thaum::Runtime::Suspender.suspend(app:, terminal: ResumedTerminal.new, queue: Thread::Queue.new, stop: -> {})

      assert_equal %i[app overlay], app.log
      assert_equal Thaum::Rect.new(x: 0, y: 6, width: 24, height: 1), o.footer.rect
    end
  end

  def test_a_plain_app_repartition_leaves_overlays_alone
    app = ResizeApp.new
    harness(app) do
      app.summon(FooterOverlay.new(app.log))
      app.log.clear
      app.repartition

      assert_equal %i[app], app.log
    end
  end

  def test_an_overlay_whose_opener_the_resize_removes_is_dismissed_and_not_laid_out_again
    app = ResizeApp.new
    harness(app) do |h|
      o = FooterOverlay.new(app.log)
      dismissed = []
      app.a.summon(o) { |on| on.dismiss { dismissed << o } }
      app.log.clear
      h.resize(8, 6)

      assert_equal [o], dismissed
      assert_equal %i[app], app.log
    end
  end
end
