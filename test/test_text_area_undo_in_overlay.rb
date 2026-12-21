# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# A focused TextArea inside an overlay consumes the undo and redo keys, so
# the overlay's on_key (which an App's would be outside one) never sees
# them; with empty key lists they bubble to the overlay again.
class TestTextAreaUndoInOverlay < Minitest::Test
  class App
    include Thaum::App

    def partition = vertical { region(height: :fill) { nil } }
  end

  class Dialog
    include Thaum::Overlay

    attr_reader :area, :log

    def initialize(**)
      @area = Thaum::TextArea.new(**)
      @log = []
    end

    def partition
      field = area
      vertical { region(height: :fill) { field } }
    end

    def on_key(event) = @log << [event.key, event.ctrl, event.alt]
  end

  def summon(dialog)
    app = App.new
    Thaum::Test::Harness.run(app, cols: 20, rows: 4) do |h|
      app.summon(dialog)
      yield h
    end
  end

  def test_the_undo_keys_stop_at_a_text_area_in_an_overlay
    dialog = Dialog.new
    summon(dialog) do |h|
      h.type("hi").key("_", ctrl: true)

      assert_equal "", dialog.area.value
      h.key("y", ctrl: true).key("_", ctrl: true).key("_", ctrl: true, alt: true)

      assert_equal "hi", dialog.area.value
      assert_empty dialog.log
    end
  end

  def test_with_no_undo_keys_they_reach_the_overlay
    dialog = Dialog.new(undo_keys: [], redo_keys: [])
    summon(dialog) do |h|
      h.type("hi").key("_", ctrl: true).key("y", ctrl: true)

      assert_equal "hi", dialog.area.value
      assert_equal [["_", true, false], ["y", true, false]], dialog.log
    end
  end
end
