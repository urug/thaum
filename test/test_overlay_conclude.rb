# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Only an Overlay concludes itself: the value comes from what the user did
# in it. conclude is private, so code outside the Overlay can't end it with
# a value; it dismisses the Overlay and acts on the result itself. Inside
# the Overlay, conclude works from its own methods, key_mapping and
# event_mapping targets included. dismiss stays public.
class TestOverlayConclude < Minitest::Test
  class ConfirmOverlay
    include Thaum::Overlay

    key_mapping "y" => :answer_yes
    event_mapping Thaum::Button::PressedEvent => :pressed

    attr_reader :button

    def initialize = @button = Thaum::Button.new(label: "Yes")

    def partition
      button = @button
      vertical { region(height: 1) { button } }
    end

    private

    def answer_yes = conclude(:by_key)
    def pressed(_event) = conclude(:by_button)
  end

  class EmptyApp
    include Thaum::App

    def partition = vertical { region(height: :fill) { nil } }
  end

  def harness(&) = Thaum::Test::Harness.run(EmptyApp.new, cols: 20, rows: 3, &)

  def summon_logged(app, overlay)
    got = []
    app.summon(overlay) do |on|
      on.conclude { |value| got << [:concluded, value] }
      on.dismiss  { got << :dismissed }
    end
    got
  end

  def test_conclude_from_outside_the_overlay_raises_no_method_error
    harness do |h|
      overlay = ConfirmOverlay.new
      got = summon_logged(h.app, overlay)

      assert_raises(NoMethodError) { overlay.conclude(1) }
      assert_equal [overlay], h.app.thaum_overlays
      assert_empty got
    end
  end

  def test_dismiss_from_outside_the_overlay_still_ends_it
    harness do |h|
      overlay = ConfirmOverlay.new
      got = summon_logged(h.app, overlay)
      overlay.dismiss

      assert_equal [:dismissed], got
      assert_empty h.app.thaum_overlays
    end
  end

  def test_a_private_key_mapping_target_that_calls_conclude_ends_the_overlay_with_its_value
    harness do |h|
      overlay = ConfirmOverlay.new
      got = summon_logged(h.app, overlay)
      h.key("y")

      assert_equal [%i[concluded by_key]], got
      assert_empty h.app.thaum_overlays
    end
  end

  def test_a_private_event_mapping_target_that_calls_conclude_ends_the_overlay_with_its_value
    harness do |h|
      overlay = ConfirmOverlay.new
      got = summon_logged(h.app, overlay)
      h.key(:enter)

      assert_equal [%i[concluded by_button]], got
      assert_empty h.app.thaum_overlays
    end
  end

  def test_the_strict_mapped_method_check_accepts_private_targets_that_call_conclude
    assert_nil ConfirmOverlay.new.thaum_check_mapped_methods!(strict: true)
  end
end
