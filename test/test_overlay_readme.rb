# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# The confirm dialog from the README's "Overlays" section, copied as it is
# there, answers the keys it documents.
class TestOverlayReadme < Minitest::Test
  class ConfirmOverlay
    include Thaum::Overlay

    def initialize(question)
      @text = Thaum::Text.new(content: question)
    end

    # Escape isn't mapped, so it falls through to the default on_key, which
    # dismisses the dialog.
    key_mapping "y" => :answer_yes,
                "n" => :answer_no

    # It holds nothing focusable, so it says it takes the keyboard.
    def focusable? = true

    def partition
      centered(width: 30, height: 3, press: :dismiss, style: :dim) { @text }
    end

    private

    def answer_yes = conclude(true)
    def answer_no = conclude(false)
  end

  class Field
    include Thaum::Sigil

    attr_reader :keys

    def initialize = @keys = []
    def focusable? = true
    def on_key(event) = @keys << event.key
    def render(canvas:, theme:); end
  end

  class FieldApp
    include Thaum::App

    attr_reader :field, :got
    attr_accessor :at_startup

    def initialize
      @field = Field.new
      @got = []
    end

    def partition
      field = @field
      vertical { region(height: :fill) { field } }
    end

    def on_mount
      ask if at_startup
    end

    def ask
      summon(ConfirmOverlay.new("Delete?")) do |on|
        on.conclude { |yes| @got << yes }
        on.dismiss  { @got << :dismissed }
      end
    end
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 40, rows: 10, &)

  def test_y_answers_yes_and_the_field_below_never_sees_it
    app = FieldApp.new
    harness(app) do |h|
      app.ask
      h.key("y")

      assert_equal [true], app.got
      assert_empty app.field.keys
    end
  end

  def test_escape_dismisses_it
    app = FieldApp.new
    harness(app) do |h|
      app.ask
      h.key(:escape)

      assert_equal [:dismissed], app.got
    end
  end

  def test_summoned_at_startup_it_holds_the_keyboard_and_gives_it_back
    app = FieldApp.new
    app.at_startup = true
    harness(app) do |h|
      assert_nil h.focused
      h.key("n")

      assert_equal [false], app.got
      assert_empty app.field.keys
      assert_same app.field, h.focused
    end
  end
end
