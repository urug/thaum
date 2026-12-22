# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require "support/mount_nesting"

# A summoned Overlay mounts before anything in its tree, and an Octagram in
# it before everything inside that; when the Overlay ends, everything inside
# each Octagram unmounts before it, and the Overlay unmounts last.
class TestOverlayMountNesting < Minitest::Test
  include MountNesting

  # Holds a Section (an Octagram around a FormPanel) beside a plain field.
  class FormOverlay
    include Thaum::Overlay

    attr_reader :section

    def initialize(log)
      @log     = log
      @section = MountNesting::Section.new(:section, log)
      @note    = Thaum::Text.new(content: "note")
    end

    def on_mount   = @log << %i[mount overlay]
    def on_unmount = @log << %i[unmount overlay]

    def partition
      section = @section
      note    = @note
      vertical do
        region(height: 2) { section }
        region(height: 1) { note }
      end
    end
  end

  class EmptyApp
    include Thaum::App

    def partition = vertical { region(height: :fill) { nil } }
  end

  def harness(&) = Thaum::Test::Harness.run(EmptyApp.new, cols: 20, rows: 4, &)

  def test_an_opening_overlay_mounts_before_everything_inside_it
    harness do |h|
      log = []
      overlay = FormOverlay.new(log)
      h.app.summon(overlay)

      assert_mounts_inside(log, outer: :overlay, inner: section_names(overlay.section))
      assert_section_mounted_outside_in(log, overlay.section)
    end
  end

  def test_an_ending_overlay_unmounts_its_octagrams_after_their_contents_and_itself_last
    harness do |h|
      log = []
      overlay = FormOverlay.new(log)
      h.app.summon(overlay)
      log.clear
      overlay.dismiss
      section = overlay.section
      panel   = section.panel

      assert_unmounts_outside(log, outer: section.name, inner: section_names(section).drop(1))
      assert_unmounts_outside(log, outer: panel.name, inner: panel.fields.map(&:name))
      assert_equal %i[unmount overlay], log.last, "the Overlay must unmount last: #{log.inspect}"
    end
  end
end
