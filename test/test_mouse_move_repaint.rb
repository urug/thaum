# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# :move arrives once per cell the pointer crosses, so dispatch does not mark
# the app dirty for it. Whatever reacts to the pointer asks for its own frame.
class TestMouseMoveRepaint < Minitest::Test
  # Row 0: two Buttons. Row 1: Text. Row 2: a Button that only holds focus,
  # which shares the hover background. Row 3 down: no Sigil.
  class HoverApp
    include Thaum::App

    def initialize
      @left  = Thaum::Button.new(label: "L")
      @right = Thaum::Button.new(label: "R")
      @text  = Thaum::Text.new(content: "plain")
      @focus = Thaum::Button.new(label: "F")
    end

    def initial_focus = @focus

    def partition
      vertical do
        region(height: 1) do
          horizontal do
            region(width: 10) { @left }
            region(width: 10) { @right }
          end
        end
        region(height: 1) { @text }
        region(height: 1) { @focus }
      end
    end
  end

  class PointerSigil
    include Thaum::Sigil

    redraws_on :column

    def on_mouse(event) = self.column = event.x

    def render(canvas:, theme:)
      canvas.text(content: "col:#{@column}", fg: theme.fg)
    end
  end

  class PointerApp
    include Thaum::App

    def partition
      vertical { region(height: 1) { @pointer ||= PointerSigil.new } }
    end
  end

  HOVER = Thaum::Themes::DEFAULT.hover

  def harness(app = HoverApp.new, &) = Thaum::Test::Harness.run(app, cols: 20, rows: 10, &)

  def move(harness, x:, y:) = harness.mouse(action: :move, x:, y:)

  def bg(harness, x:, y:) = harness.buffer.cell(x:, y:).style&.bg

  def assert_new_frames(expected, harness)
    before = harness.frames
    yield

    assert_equal expected, harness.frames - before, "frames painted"
  end

  # Leaves the keyboard with the App, so the Button is never drawn focused
  # (focus shares the hover background).
  class PointerOnlyOverlay < TestSupport::PlacedOverlay
    def takes_keyboard? = false
  end

  def summon_button(harness)
    harness.app.summon(PointerOnlyOverlay.new(Thaum::Button.new(label: "M"), width: 6, x: 2, y: 5))
    # A tick paints the overlay, so later frames belong to the pointer.
    harness.tick
  end

  def test_moves_over_a_text_paint_nothing
    harness do |h|
      assert_new_frames(0, h) { 10.times { |x| move(h, x:, y: 1) } }
    end
  end

  def test_moves_over_empty_space_paint_nothing
    harness do |h|
      assert_new_frames(0, h) { 10.times { |x| move(h, x:, y: 3) } }
    end
  end

  def test_moves_outside_an_overlays_sigil_paint_nothing
    harness do |h|
      summon_button(h)

      assert_new_frames(0, h) { 10.times { |x| move(h, x:, y: 8) } }
    end
  end

  def test_moves_within_a_button_paint_only_the_hover_change
    harness do |h|
      assert_new_frames(1, h) { 10.times { |x| move(h, x:, y: 0) } }
    end
  end

  def test_moves_within_an_overlay_button_paint_only_the_hover_change
    harness do |h|
      summon_button(h)

      assert_new_frames(1, h) { (2..7).each { |x| move(h, x:, y: 5) } }
      assert_equal HOVER, bg(h, x: 2, y: 5)
    end
  end

  def test_leaving_a_button_for_empty_space_repaints_it
    harness do |h|
      move(h, x: 4, y: 0)

      assert_equal HOVER, bg(h, x: 4, y: 0)
      assert_new_frames(1, h) { move(h, x: 4, y: 3) }
      refute_equal HOVER, bg(h, x: 4, y: 0)
    end
  end

  def test_leaving_a_button_for_another_sigil_repaints_it
    harness do |h|
      move(h, x: 4, y: 0)

      assert_equal HOVER, bg(h, x: 4, y: 0)
      assert_new_frames(1, h) { move(h, x: 4, y: 1) }
      refute_equal HOVER, bg(h, x: 4, y: 0)
    end
  end

  def test_moving_between_buttons_repaints_both_in_one_frame
    harness do |h|
      move(h, x: 4, y: 0)

      assert_new_frames(1, h) { move(h, x: 14, y: 0) }
      refute_equal HOVER, bg(h, x: 4, y: 0)
      assert_equal HOVER, bg(h, x: 14, y: 0)
    end
  end

  def test_leaving_an_overlay_button_repaints_it
    harness do |h|
      summon_button(h)
      move(h, x: 4, y: 5)

      assert_equal HOVER, bg(h, x: 2, y: 5)
      assert_new_frames(1, h) { move(h, x: 15, y: 8) }
      refute_equal HOVER, bg(h, x: 2, y: 5)
    end
  end

  # The way docs/reactive-attributes.md tells a custom Sigil to react to :move.
  def test_a_redraws_on_attribute_set_on_move_repaints
    harness(PointerApp.new) do |h|
      assert_new_frames(1, h) { move(h, x: 7, y: 0) }
      assert_includes h.text, "col:7"
      assert_new_frames(0, h) { move(h, x: 7, y: 0) }
    end
  end

  # Only :move opts out. Dispatch still repaints after every other action.
  def test_other_mouse_actions_still_repaint
    harness do |h|
      %i[press drag release scroll].each do |action|
        assert_new_frames(1, h) { h.mouse(action:, button: :left, x: 4, y: 3) }
      end
    end
  end
end
