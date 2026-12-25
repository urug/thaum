# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Every frame draws every Sigil and Octagram that has a rect, the App's tree
# and every open Overlay's tree (covered nodes included), into a buffer that
# starts empty. No node is skipped because its own state didn't change, so a
# render may read state it never declared. When a frame happens is not
# promised: a timer's write shows only once something asks for a frame.
class TestEveryFrameDrawsEveryNode < Minitest::Test
  # Reads the cart it was handed and declares nothing: no rerenders_on, no
  # request_render. Counts its renders so a covered one can be observed.
  class StatusBar
    include Thaum::Sigil

    attr_reader :renders

    def initialize(cart)
      @cart = cart
      @renders = 0
    end

    def render(canvas:, theme:)
      @renders += 1
      canvas.text(content: "items:#{@cart.count}", fg: theme.fg)
    end
  end

  # Draws its mark until hidden; hidden, it draws nothing at all.
  class Mark
    include Thaum::Sigil

    rerenders_on :hidden

    def render(canvas:, theme:)
      canvas.text(content: "XX", fg: theme.fg) unless @hidden
    end
  end

  class CartApp
    include Thaum::App

    key_mapping "a" => :add_item,
                "h" => :hide_mark

    attr_reader :cart, :status, :mark

    def initialize
      @cart = []
      @status = StatusBar.new(@cart)
      @mark = Mark.new
    end

    def partition
      vertical do
        region(height: 1) { @status }
        region(height: 1) { @mark }
        region(height: :fill) { nil }
      end
    end

    def add_item = @cart << :item

    def start_restocking = every(5) { add_item }

    private

    def hide_mark = @mark.hidden = true
  end

  # Covers the StatusBar's row and leaves the keyboard with the App.
  class Cover < TestSupport::PlacedOverlay
    def focusable? = false
  end

  def harness(&) = Thaum::Test::Harness.run(CartApp.new, cols: 20, rows: 4, &)

  def row(harness, y) = harness.text.lines[y].to_s.rstrip

  def test_a_sigil_reading_undeclared_app_state_shows_the_new_value_on_a_frame_a_key_started
    harness do |h|
      assert_equal "items:0", row(h, 0)

      h.type("a")

      assert_equal "items:1", row(h, 0)
    end
  end

  def test_a_sigil_covered_by_an_open_overlay_is_still_rendered_each_frame
    harness do |h|
      h.app.summon(Cover.new(Thaum::Text.new(content: "COVER"), width: :fill, x: 0, y: 0))
      h.tick

      assert_equal "COVER", row(h, 0)

      before = h.app.status.renders
      h.type("aa")

      assert_equal 2, h.app.status.renders - before
      assert_equal 2, h.app.cart.count
    end
  end

  def test_a_timer_write_shows_only_once_something_requests_a_frame
    harness do |h|
      h.app.start_restocking
      frames = h.frames
      h.tick(delta: 5)

      assert_equal 1, h.app.cart.count, "the timer fired"
      assert_equal frames, h.frames, "a tick alone paints nothing"
      assert_equal "items:0", row(h, 0)

      h.app.request_render
      h.tick

      assert_equal "items:1", row(h, 0)
    end
  end

  def test_a_frame_starts_from_an_empty_buffer
    harness do |h|
      assert_equal "XX", row(h, 1)

      h.type("h")

      assert_equal "", row(h, 1)
    end
  end
end
