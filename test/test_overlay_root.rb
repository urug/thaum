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
end
