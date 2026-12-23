# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# The App opens one framework-owned toaster at startup, above every overlay
# for good. Overlays summoned later open below it. It never takes the
# keyboard, no cascade or Escape ends it, and while it holds no toasts it
# passes every mouse event through and draws nothing.
class TestOverlayToaster < Minitest::Test
  class Pad
    include Thaum::Sigil

    attr_reader :contexts

    def initialize(name, log, mark: nil)
      @name = name
      @log = log
      @mark = mark
      @contexts = []
    end

    def on_mouse(event) = @log << [@name, event.action]
    def on_mouse_leave = @log << [@name, :leave]
    def on_key(event) = @log << [@name, event.key]
    def on_update(context) = @contexts << context
    def render(canvas:, theme:) = (canvas.text(content: @mark, fg: theme.fg) if @mark)
  end

  class PadApp
    include Thaum::App

    def change_context(hash) = update_context(hash)

    attr_reader :log, :a

    def initialize
      @log = []
      @a = Pad.new(:a, @log, mark: "a")
    end

    def partition
      a = @a
      vertical { region(height: :fill) { a } }
    end
  end

  # An always-on-top root holding a Sigil on row 0.
  class TopRow
    include Thaum::Overlay

    attr_reader :pad

    def initialize(log) = (@pad = Pad.new(:top, log, mark: "T"))
    def focusable? = false

    def partition
      pad = @pad
      vertical do
        region(height: 1) { pad }
        backdrop(height: :fill, press: :pass)
      end
    end
  end

  def harness(app = PadApp.new, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 4, &)

  def press(h, x, y) = h.mouse(action: :press, button: :left, x:, y:)

  def test_the_app_has_a_toaster_from_startup_that_is_not_a_summoned_overlay
    harness do |h|
      toaster = h.app.thaum_toaster

      assert_kind_of Thaum::Toaster, toaster
      assert toaster.thaum_mounted
      assert_same toaster, toaster.thaum_root
      assert_empty h.app.thaum_overlays
    end
  end

  def test_an_empty_toaster_passes_the_mouse_through_and_draws_nothing
    harness do |h|
      h.tick
      press(h, 2, 1)
      h.mouse(action: :release, button: :left, x: 2, y: 1)
      h.mouse(action: :move, x: 3, y: 1)

      assert_equal [%i[a press], %i[a release], %i[a move]], h.app.log
      assert_equal "a", h.text.lines.first.strip
    end
  end

  def test_the_toaster_never_takes_the_keyboard_and_escape_does_not_end_it
    harness do |h|
      h.key("x").key(:escape)

      assert_same h.app.a, h.focused
      assert_equal [[:a, "x"], %i[a escape]], h.app.log
      assert h.app.thaum_toaster.thaum_mounted
    end
  end

  def test_ending_overlays_never_reaches_the_toaster
    harness do |h|
      overlay = TestSupport::PlacedOverlay.new(Pad.new(:x, h.app.log))
      h.app.summon(overlay)
      overlay.dismiss

      assert h.app.thaum_toaster.thaum_mounted
      assert_same h.app, h.app.thaum_toaster.thaum_app
    end
  end

  def test_the_toaster_is_laid_out_again_on_resize
    harness do |h|
      h.resize(12, 6)

      assert_equal Thaum::Rect.new(x: 0, y: 0, width: 12, height: 6), h.app.thaum_toaster.rect
    end
  end

  # --- always on top ---

  def open_top(h)
    top = TopRow.new(h.app.log)
    h.app.thaum_open_top_root(top)
    top
  end

  def test_an_overlay_summoned_later_opens_below_an_always_on_top_root
    harness do |h|
      top = open_top(h)
      h.app.summon(TestSupport::PlacedOverlay.new(Pad.new(:x, h.app.log, mark: "O"), width: 10))
      h.tick
      press(h, 2, 0)

      assert_equal "T", h.text.lines.first.strip
      assert_equal [%i[top press]], h.app.log
      refute_includes h.app.thaum_overlays, top
    end
  end

  def test_an_always_on_top_root_and_its_sigils_tick_and_get_context_updates
    harness do |h|
      top = open_top(h)
      fired = []
      top.after(0.1) { fired << :root }
      top.pad.after(0.1) { fired << :sigil }
      h.tick(delta: 0.1)
      h.app.change_context(page: 2)

      assert_equal %i[root sigil], fired
      assert_equal [{ page: 2 }], top.pad.contexts
    end
  end

  def test_the_mouse_passes_an_always_on_top_roots_pass_backdrop_to_the_app
    harness do |h|
      open_top(h)
      h.mouse(action: :move, x: 2, y: 1)
      h.mouse(action: :move, x: 2, y: 0)

      assert_equal [%i[a move], %i[a leave], %i[top move]], h.app.log
    end
  end

  def test_the_pointer_moving_off_an_always_on_top_sigil_leaves_it
    harness do |h|
      open_top(h)
      h.mouse(action: :move, x: 2, y: 0)
      h.mouse(action: :move, x: 2, y: 1)

      assert_equal [%i[top move], %i[top leave], %i[a move]], h.app.log
    end
  end
end
