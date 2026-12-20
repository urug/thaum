# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# An overlay is a second root above the App's tree: it is laid out at the
# whole screen, keeps its own leaf index, and paints over the App wherever
# it places something. Where it places nothing, the App shows through.
# These tests open it with the framework-internal thaum_open_overlay; the
# public summon is built on top of it.
class TestOverlayRoot < Minitest::Test
  class RowsApp
    include Thaum::App

    attr_reader :rows

    def initialize
      @rows = %w[aaaaaaaaaa bbbbbbbbbb cccccccccc].map { |s| Thaum::Text.new(content: s) }
    end

    def partition
      r = rows
      vertical { r.each { |row| region(height: 1) { row } } }
    end
  end

  # Places `label` 3 wide at column 2 of row 1; everything else is empty.
  class LabelOverlay
    include Thaum::Overlay

    attr_reader :label

    def initialize(text = "XYZ") = @label = Thaum::Text.new(content: text)

    def partition
      l = label
      vertical do
        region(height: 1) { nil }
        region(height: 1) do
          horizontal do
            region(width: 2) { nil }
            region(width: 3) { l }
            region(width: :fill) { nil }
          end
        end
        region(height: :fill) { nil }
      end
    end
  end

  # An Octagram holding the given children side by side.
  class Row
    include Thaum::Octagram

    attr_accessor :children

    def initialize(children) = @children = children

    def partition
      kids = children
      horizontal { kids.each { |c| region(width: 1) { c } } }
    end
  end

  # Two Octagrams on row 0, `left` and `right`, each holding Text children.
  class TwoRowsOverlay
    include Thaum::Overlay

    attr_reader :left, :right

    def initialize(left, right)
      @left  = Row.new(left)
      @right = Row.new(right)
    end

    def partition
      l = left
      r = right
      vertical do
        region(height: 1) do
          horizontal do
            region(width: 5) { l }
            region(width: 5) { r }
          end
        end
        region(height: :fill) { nil }
      end
    end
  end

  # A plain Layout (no handlers) holding the given children side by side.
  class PlainRow
    include Thaum::Layout

    attr_accessor :children

    def initialize(children) = @children = children

    def partition
      kids = children
      horizontal { kids.each { |c| region(width: 1) { c } } }
    end
  end

  # One plain Layout on row 0.
  class PlainOverlay
    include Thaum::Overlay

    attr_reader :row

    def initialize(children) = @row = PlainRow.new(children)

    def partition
      r = row
      vertical do
        region(height: 1) { r }
        region(height: :fill) { nil }
      end
    end
  end

  def letter(char) = Thaum::Text.new(content: char)

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 3, &)

  def test_an_overlay_is_its_own_root_and_its_nodes_have_it_as_theirs
    app = RowsApp.new
    harness(app) do
      overlay = LabelOverlay.new
      app.thaum_open_overlay(overlay)

      assert_same overlay, overlay.thaum_root
      assert_same overlay, overlay.label.thaum_root
      assert_same app, overlay.label.thaum_app
    end
  end

  def test_an_overlay_keeps_its_own_leaf_index_apart_from_the_apps
    app = RowsApp.new
    harness(app) do
      overlay = LabelOverlay.new
      app.thaum_open_overlay(overlay)

      assert_equal [overlay.label], overlay.thaum_leaf_sigils
      assert_equal app.rows, app.thaum_leaf_sigils
    end
  end

  def test_an_overlays_nodes_are_mounted_when_it_opens
    app = RowsApp.new
    harness(app) do
      overlay = LabelOverlay.new
      app.thaum_open_overlay(overlay)

      assert overlay.thaum_mounted
      assert overlay.label.thaum_mounted
    end
  end

  def test_an_overlay_paints_over_the_app_and_the_app_shows_where_it_places_nothing
    app = RowsApp.new
    harness(app) do |h|
      app.thaum_open_overlay(LabelOverlay.new)
      h.tick

      assert_equal "aaaaaaaaaa\nbbXYZbbbbb\ncccccccccc", h.text
    end
  end

  def test_a_later_overlay_paints_over_an_earlier_one
    app = RowsApp.new
    harness(app) do |h|
      app.thaum_open_overlay(LabelOverlay.new("XYZ"))
      app.thaum_open_overlay(LabelOverlay.new("QR"))
      h.tick

      assert_equal "aaaaaaaaaa\nbbQR bbbbb\ncccccccccc", h.text
    end
  end

  def test_a_nested_repartition_inside_an_overlay_updates_the_overlays_leaf_index_and_not_the_apps
    app = RowsApp.new
    harness(app) do
      a = letter("a")
      b = letter("b")
      overlay = TwoRowsOverlay.new([a], [])
      app.thaum_open_overlay(overlay)
      overlay.right.children = [b]
      overlay.right.repartition

      assert_equal [a, b], overlay.thaum_leaf_sigils
      assert_equal app.rows, app.thaum_leaf_sigils
      assert_same overlay, b.thaum_root
      assert b.thaum_mounted
    end
  end

  def test_a_sigil_moved_between_octagrams_inside_an_overlay_stays_mounted
    app = RowsApp.new
    harness(app) do
      moved = letter("m")
      overlay = TwoRowsOverlay.new([moved], [])
      app.thaum_open_overlay(overlay)
      log = []
      moved.define_singleton_method(:on_unmount) { log << :unmount }
      overlay.right.children = [moved]
      overlay.left.children  = []
      overlay.right.repartition
      overlay.left.repartition

      assert_empty log
      assert moved.thaum_mounted
      assert_same overlay, moved.thaum_root
    end
  end

  def test_a_sigil_repartitioned_out_of_an_overlay_is_detached
    app = RowsApp.new
    harness(app) do
      gone = letter("g")
      overlay = TwoRowsOverlay.new([gone], [])
      app.thaum_open_overlay(overlay)
      overlay.left.children = []
      overlay.left.repartition

      refute gone.thaum_mounted
      assert_nil gone.thaum_root
      assert_empty overlay.thaum_leaf_sigils
    end
  end

  def test_an_overlay_repartitioning_itself_keeps_its_leaves_apart_from_the_apps
    app = RowsApp.new
    harness(app) do |h|
      overlay = LabelOverlay.new
      app.thaum_open_overlay(overlay)
      overlay.label.content = "QQQ"
      overlay.repartition
      h.tick

      assert_equal [overlay.label], overlay.thaum_leaf_sigils
      assert_equal app.rows, app.thaum_leaf_sigils
      assert_equal "aaaaaaaaaa\nbbQQQbbbbb\ncccccccccc", h.text
    end
  end

  def test_a_plain_layout_inside_an_overlay_can_repartition
    app = RowsApp.new
    harness(app) do |h|
      added = letter("p")
      overlay = PlainOverlay.new([])
      app.thaum_open_overlay(overlay)
      overlay.row.children = [added]
      overlay.row.repartition
      h.tick

      assert added.thaum_mounted
      assert_equal [added], overlay.thaum_leaf_sigils
      assert_equal "paaaaaaaaa", h.text.lines.first.chomp
    end
  end

  def test_closing_an_overlay_unmounts_its_nodes_and_stops_painting_it
    app = RowsApp.new
    harness(app) do |h|
      overlay = LabelOverlay.new
      app.thaum_open_overlay(overlay)
      log = []
      overlay.label.define_singleton_method(:on_unmount) { log << :label }
      overlay.define_singleton_method(:on_unmount) { log << :overlay }

      app.thaum_close_overlay(overlay)
      h.tick

      assert_equal %i[label overlay], log
      assert_nil overlay.label.thaum_root
      refute overlay.thaum_mounted
      assert_empty app.thaum_overlays
      assert_equal "aaaaaaaaaa\nbbbbbbbbbb\ncccccccccc", h.text
    end
  end

  def test_closing_an_overlay_twice_does_nothing_the_second_time
    app = RowsApp.new
    harness(app) do
      overlay = LabelOverlay.new
      app.thaum_open_overlay(overlay)
      app.thaum_close_overlay(overlay)
      log = []
      overlay.define_singleton_method(:on_unmount) { log << :overlay }

      app.thaum_close_overlay(overlay)

      assert_empty log
    end
  end
end
