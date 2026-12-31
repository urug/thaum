# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# centered(width:, height:, press:) { ... } in an overlay's partition lays
# its block out in a region of that size in the middle of the screen, with
# a backdrop on every side carrying press:.
class TestOverlayCentered < Minitest::Test
  class Pad
    include Thaum::Sigil

    def initialize(name, log)
      @name = name
      @log = log
    end

    def inspect = "#<Pad #{@name}>"
    def focusable? = true
    def on_mouse(event) = @log << [@name, event.action]
    def render(canvas:, theme:); end
  end

  class PadApp
    include Thaum::App

    attr_reader :log

    def initialize = @log = []
    def partition = vertical { region(height: :fill) { nil } }
    def on_mouse(event) = @log << [:app, event.action]
  end

  class BoxOverlay
    include Thaum::Overlay

    attr_reader :box
    attr_accessor :size, :press

    def initialize(log, **size)
      @box = Pad.new(:box, log)
      @size = size
      @press = nil
    end

    def partition
      box = @box
      opts = press ? size.merge(press:) : size
      centered(**opts) { box }
    end
  end

  # The shape of the spec's confirm dialog: a question over two choices.
  class ConfirmOverlay
    include Thaum::Overlay

    attr_reader :question, :yes, :no

    def initialize(log)
      @question = Pad.new(:question, log)
      @yes = Pad.new(:yes, log)
      @no = Pad.new(:no, log)
    end

    def partition
      centered(width: 6, height: 3, press: :dismiss) do
        vertical do
          region(height: :fill) { question }
          region(height: 1) do
            horizontal do
              region(width: :fill) { yes }
              region(width: :fill) { no }
            end
          end
        end
      end
    end

    def initial_focus = no
  end

  def harness(app, cols: 10, rows: 6, &) = Thaum::Test::Harness.run(app, cols:, rows:, &)
  def rect(x, y, width, height) = Thaum::Rect.new(x:, y:, width:, height:)
  def press(h, x, y) = h.mouse(action: :press, button: :left, x:, y:)

  def test_the_block_is_laid_out_in_the_middle_of_the_screen
    app = PadApp.new
    harness(app) do
      overlay = BoxOverlay.new(app.log, width: 4, height: 2)
      app.summon(overlay)

      assert_equal rect(3, 2, 4, 2), overlay.box.rect
    end
  end

  def test_sizes_take_percentages_and_follow_a_resize
    app = PadApp.new
    harness(app) do |h|
      overlay = BoxOverlay.new(app.log, width: "50%", height: "50%")
      app.summon(overlay)

      # An odd remainder leaves the extra cell after the block.
      assert_equal rect(2, 1, 5, 3), overlay.box.rect
      h.resize(20, 10)

      assert_equal rect(5, 2, 10, 5), overlay.box.rect
    end
  end

  def test_a_block_larger_than_the_screen_is_laid_out_at_the_screen_size
    app = PadApp.new
    harness(app) do
      overlay = BoxOverlay.new(app.log, width: 40, height: 20)
      app.summon(overlay)

      assert_equal rect(0, 0, 10, 6), overlay.box.rect
    end
  end

  def test_a_press_on_any_side_with_press_dismiss_dismisses
    [[5, 0], [0, 3], [9, 3], [5, 5]].each do |x, y|
      app = PadApp.new
      harness(app) do |h|
        overlay = BoxOverlay.new(app.log, width: 4, height: 2)
        overlay.press = :dismiss
        app.summon(overlay)
        press(h, x, y)

        assert_empty app.thaum_overlays, "press at (#{x}, #{y})"
        assert_empty app.log
      end
    end
  end

  def test_by_default_a_press_around_the_block_is_eaten_and_the_overlay_stays
    [[5, 0], [0, 3], [9, 3], [5, 5]].each do |x, y|
      app = PadApp.new
      harness(app) do |h|
        overlay = BoxOverlay.new(app.log, width: 4, height: 2)
        app.summon(overlay)
        press(h, x, y)

        assert_equal [overlay], app.thaum_overlays, "press at (#{x}, #{y})"
        assert_empty app.log
      end
    end
  end

  def test_the_spec_confirm_dialog_lays_out_takes_the_keyboard_and_dismisses_on_a_press_outside
    app = PadApp.new
    harness(app, cols: 20, rows: 9) do |h|
      overlay = ConfirmOverlay.new(app.log)
      dismissed = []
      app.summon(overlay) { |on| on.dismiss { dismissed << :outside } }

      assert_equal rect(7, 3, 6, 2), overlay.question.rect
      assert_equal rect(7, 5, 3, 1), overlay.yes.rect
      assert_equal rect(10, 5, 3, 1), overlay.no.rect
      assert_same overlay.no, h.focused
      press(h, 8, 5)

      assert_equal [%i[yes press]], app.log
      press(h, 1, 1)

      assert_equal [:outside], dismissed
    end
  end
end
