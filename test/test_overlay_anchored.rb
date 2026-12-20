# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# below, above and beside place an overlay's content next to an anchor (a
# Sigil, an Octagram or a Rect), with backdrop all around. Each prefers
# its own side and takes the other when its own has less room than the
# content needs and the other has more. The content is shifted along the
# anchor's edge to stay on screen, and cut to the room there is.
class TestOverlayAnchored < Minitest::Test
  class Pad
    include Thaum::Sigil

    def initialize(name, log)
      @name = name
      @log = log
    end

    def on_mouse(event) = @log << [@name, event.action]
    def render(canvas:, theme:); end
  end

  # One anchor Sigil, aw wide and 1 high, at (ax, ay).
  class AnchorApp
    include Thaum::App

    attr_reader :log, :anchor
    attr_accessor :ax, :ay, :aw, :hidden

    def initialize(ax: 2, ay: 3, aw: 6)
      @log = []
      @anchor = Pad.new(:anchor, @log)
      @ax = ax
      @ay = ay
      @aw = aw
    end

    def partition
      anchor = @anchor
      ax = @ax
      aw = @aw
      vertical do
        region(height: @ay) { nil }
        region(height: 1) do
          horizontal do
            region(width: ax) { nil }
            region(width: aw) { anchor unless hidden }
            region(width: :fill) { nil }
          end
        end
        region(height: :fill) { nil }
      end
    end

    def on_mouse(event) = @log << [:app, event.action]
  end

  # Lays its content out with `place`, called in partition with the
  # content as the block.
  class Placed
    include Thaum::Overlay

    attr_reader :content

    def initialize(log, &place)
      @content = Pad.new(:content, log)
      @place = place
    end

    def partition
      content = @content
      instance_exec(-> { content }, &@place)
    end
  end

  def harness(app, cols: 20, rows: 10, &) = Thaum::Test::Harness.run(app, cols:, rows:, &)

  def place(app, &)
    overlay = Placed.new(app.log, &)
    app.summon(overlay)
    overlay.content.rect
  end

  def rect(x, y, width, height) = Thaum::Rect.new(x:, y:, width:, height:)

  # --- below ---

  def test_below_puts_the_content_under_the_anchor_at_its_left_edge
    app = AnchorApp.new
    harness(app) do
      placed = place(app) { |c| below(app.anchor, width: 8, height: 3, &c) }

      assert_equal rect(2, 4, 8, 3), placed
    end
  end

  def test_below_goes_above_when_there_is_not_room_below_and_there_is_more_above
    app = AnchorApp.new(ay: 8)
    harness(app) do
      placed = place(app) { |c| below(app.anchor, width: 8, height: 3, &c) }

      assert_equal rect(2, 5, 8, 3), placed
    end
  end

  def test_below_with_room_on_neither_side_takes_the_roomier_side_and_cuts_the_content
    app = AnchorApp.new(ay: 2)
    harness(app, rows: 6) do
      placed = place(app) { |c| below(app.anchor, width: 8, height: 5, &c) }

      assert_equal rect(2, 3, 8, 3), placed
    end
  end

  def test_below_stays_below_on_a_tie
    app = AnchorApp.new(ay: 2)
    harness(app, rows: 5) do
      placed = place(app) { |c| below(app.anchor, width: 8, height: 3, &c) }

      assert_equal rect(2, 3, 8, 2), placed
    end
  end

  def test_below_shifts_left_to_stay_on_screen
    app = AnchorApp.new(ax: 16, aw: 4)
    harness(app) do
      placed = place(app) { |c| below(app.anchor, width: 8, height: 2, &c) }

      assert_equal rect(12, 4, 8, 2), placed
    end
  end

  def test_content_wider_than_the_screen_is_cut_to_it
    app = AnchorApp.new(ax: 5)
    harness(app) do
      placed = place(app) { |c| below(app.anchor, width: 30, height: 2, &c) }

      assert_equal rect(0, 4, 20, 2), placed
    end
  end

  # --- above ---

  def test_above_puts_the_content_over_the_anchor
    app = AnchorApp.new(ay: 5)
    harness(app) do
      placed = place(app) { |c| above(app.anchor, width: 8, height: 3, &c) }

      assert_equal rect(2, 2, 8, 3), placed
    end
  end

  def test_above_goes_below_when_there_is_not_room_above_and_there_is_more_below
    app = AnchorApp.new(ay: 1)
    harness(app) do
      placed = place(app) { |c| above(app.anchor, width: 8, height: 3, &c) }

      assert_equal rect(2, 2, 8, 3), placed
    end
  end

  # --- beside ---

  def test_beside_puts_the_content_right_of_the_anchor_at_its_top
    app = AnchorApp.new
    harness(app) do
      placed = place(app) { |c| beside(app.anchor, width: 5, height: 3, &c) }

      assert_equal rect(8, 3, 5, 3), placed
    end
  end

  def test_beside_goes_left_when_there_is_not_room_right_and_there_is_more_left
    app = AnchorApp.new(ax: 12)
    harness(app) do
      placed = place(app) { |c| beside(app.anchor, width: 5, height: 3, &c) }

      assert_equal rect(7, 3, 5, 3), placed
    end
  end

  def test_beside_shifts_up_to_stay_on_screen
    app = AnchorApp.new(ay: 8)
    harness(app) do
      placed = place(app) { |c| beside(app.anchor, width: 5, height: 4, &c) }

      assert_equal rect(8, 6, 5, 4), placed
    end
  end

  # --- anchors and options ---

  def test_a_rect_can_be_the_anchor
    app = AnchorApp.new
    harness(app) do
      placed = place(app) { |c| below(Thaum::Rect.new(x: 4, y: 6, width: 1, height: 1), width: 3, height: 2, &c) }

      assert_equal rect(4, 7, 3, 2), placed
    end
  end

  def test_the_placement_is_worked_out_again_on_resize
    app = AnchorApp.new(ay: 5)
    harness(app) do |h|
      overlay = Placed.new(app.log) { |c| below(app.anchor, width: 8, height: 3, &c) }
      app.summon(overlay)
      h.resize(20, 7)

      assert_equal rect(2, 2, 8, 3), overlay.content.rect
    end
  end

  def test_by_default_a_press_beside_the_content_dismisses_and_reaches_the_layer_below
    app = AnchorApp.new
    harness(app) do |h|
      dismissed = []
      overlay = Placed.new(app.log) { |c| below(app.anchor, width: 8, height: 3, &c) }
      app.summon(overlay) { |on| on.dismiss { dismissed << :dismissed } }
      h.mouse(action: :press, button: :left, x: 3, y: 3)

      assert_equal [:dismissed], dismissed
      assert_equal [%i[anchor press]], app.log
    end
  end

  def test_press_sets_what_the_backdrop_around_the_content_does
    app = AnchorApp.new
    harness(app) do |h|
      dismissed = []
      overlay = Placed.new(app.log) { |c| below(app.anchor, width: 8, height: 3, press: :block, &c) }
      app.summon(overlay) { |on| on.dismiss { dismissed << :dismissed } }
      h.mouse(action: :press, button: :left, x: 3, y: 3)
      h.mouse(action: :press, button: :left, x: 3, y: 5)

      assert_empty dismissed
      assert_equal [%i[content press]], app.log
    end
  end

  def test_a_size_that_is_not_an_integer_is_refused
    app = AnchorApp.new
    harness(app) do
      overlay = Placed.new(app.log) { |c| below(app.anchor, width: "50%", height: 3, &c) }
      error = assert_raises(Thaum::LayoutError) { app.summon(overlay) }

      assert_match(/below\(width: "50%"\)/, error.message)
    end
  end

  def test_an_anchor_without_a_rect_is_refused
    app = AnchorApp.new
    harness(app) do
      overlay = Placed.new(app.log) { |c| beside(:nowhere, width: 3, height: 3, &c) }
      error = assert_raises(Thaum::LayoutError) { app.summon(overlay) }

      assert_match(/beside\(:nowhere\)/, error.message)
    end
  end

  # --- an anchor off the screen ---

  def test_an_anchor_below_the_screen_puts_the_content_at_its_bottom_edge
    app = AnchorApp.new
    harness(app) do
      anchor = rect(2, 12, 1, 1)
      placed = place(app) { |c| below(anchor, width: 3, height: 2, &c) }

      assert_equal rect(2, 8, 3, 2), placed
    end
  end

  # --- following the anchor ---

  def test_a_repartition_that_moves_the_anchor_places_the_overlay_again
    app = AnchorApp.new
    harness(app) do
      overlay = Placed.new(app.log) { |c| below(app.anchor, width: 8, height: 3, &c) }
      app.summon(overlay)
      app.ay = 5
      app.ax = 4
      app.repartition

      assert_equal rect(4, 6, 8, 3), overlay.content.rect
    end
  end

  def test_a_repartition_that_removes_the_anchor_dismisses_the_overlay
    app = AnchorApp.new
    harness(app) do
      dismissed = []
      overlay = Placed.new(app.log) { |c| below(app.anchor, width: 8, height: 3, &c) }
      app.summon(overlay) { |on| on.dismiss { dismissed << :dismissed } }
      app.hidden = true
      app.repartition

      assert_equal [:dismissed], dismissed
      assert_empty app.thaum_overlays
    end
  end

  def test_an_overlay_stays_put_when_a_repartition_leaves_its_anchor_where_it_was
    app = AnchorApp.new
    harness(app) do
      overlay = Placed.new(app.log) { |c| below(app.anchor, width: 8, height: 3, &c) }
      app.summon(overlay)
      laid_out = 0
      overlay.define_singleton_method(:partition) do
        laid_out += 1
        super()
      end
      app.repartition

      assert_equal 0, laid_out
    end
  end

  def test_an_overlay_whose_partition_raises_when_its_anchor_moves_stays_put_and_is_tried_once
    app = AnchorApp.new
    harness(app) do
      overlay = Placed.new(app.log) { |c| below(app.anchor, width: 8, height: 3, &c) }
      app.summon(overlay)
      tries = 0
      overlay.define_singleton_method(:partition) do
        tries += 1
        raise "no room"
      end
      app.ay = 5
      err = capture_io { app.repartition }.last

      assert_match(/no room/, err)
      assert_equal 1, tries
      assert_equal rect(2, 4, 8, 3), overlay.content.rect
      assert_equal [overlay], app.thaum_overlays
    end
  end

  def test_an_overlay_whose_partition_raised_follows_its_anchor_again_once_it_lays_out
    app = AnchorApp.new
    harness(app) do
      overlay = Placed.new(app.log) { |c| below(app.anchor, width: 8, height: 3, &c) }
      app.summon(overlay)
      broken = true
      overlay.define_singleton_method(:partition) do
        raise "no room" if broken

        super()
      end
      app.ay = 5
      capture_io { app.repartition }
      broken = false
      app.ay = 6
      app.repartition

      assert_equal rect(2, 7, 8, 3), overlay.content.rect
    end
  end

  def test_an_overlay_anchored_in_one_that_moves_moves_too
    app = AnchorApp.new
    harness(app) do
      menu = Placed.new(app.log) { |c| below(app.anchor, width: 8, height: 3, &c) }
      app.summon(menu)
      submenu = Placed.new(app.log) { |c| beside(menu.content, width: 4, height: 2, &c) }
      app.summon(submenu)
      app.ay = 5
      app.repartition

      assert_equal rect(2, 6, 8, 3), menu.content.rect
      assert_equal rect(10, 6, 4, 2), submenu.content.rect
    end
  end

  def test_an_overlay_anchored_in_one_that_ends_is_dismissed_even_when_the_app_summoned_it
    app = AnchorApp.new
    harness(app) do
      menu = Placed.new(app.log) { |c| below(app.anchor, width: 8, height: 3, &c) }
      app.summon(menu)
      submenu = Placed.new(app.log) { |c| beside(menu.content, width: 4, height: 2, &c) }
      dismissed = []
      app.summon(submenu) { |on| on.dismiss { dismissed << :submenu } }
      menu.dismiss

      assert_equal [:submenu], dismissed
      assert_empty app.thaum_overlays
    end
  end

  def test_an_overlay_being_dismissed_is_not_laid_out_again_when_its_anchor_moves_meanwhile
    app = AnchorApp.new
    harness(app) do
      menu = Placed.new(app.log) { |c| below(app.anchor, width: 8, height: 3, &c) }
      app.summon(menu)
      mover = Pad.new(:mover, app.log)
      mover.define_singleton_method(:on_unmount) do
        app.ay = 5
        app.repartition
      end
      menu.summon(TestSupport::PlacedOverlay.new(mover, width: 3, y: 8))
      laid_out = 0
      menu.define_singleton_method(:partition) do
        laid_out += 1
        super()
      end
      menu.dismiss

      assert_equal 0, laid_out
    end
  end
end
