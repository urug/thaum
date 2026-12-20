# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Ctrl/Alt-modified character keys are app shortcuts, not text. TextInput
# must bubble them (like Button and Checkbox do) rather than swallow them.
class TestTextInputModifiedKeys < Minitest::Test
  class KeyRecordingApp
    include Thaum::App

    attr_reader :keys, :input

    def initialize
      @input = Thaum::TextInput.new(value: "ab")
      @keys  = []
    end

    def on_mount = focus(@input)
    def on_key(event) = @keys << event
    # ChangedEvents are not under test here.
    def on_event(_event) = nil
    def partition = vertical { region(height: :fill) { @input } }
  end

  def run_app(&) = Thaum::Test::Harness.run(KeyRecordingApp.new, cols: 20, rows: 3, &)

  def test_ctrl_and_alt_chars_reach_app_on_key_without_editing
    run_app do |h|
      h.key("s", ctrl: true).key("x", alt: true)

      seen = h.app.keys.map { |e| [e.key, e.ctrl?, e.alt?] }

      assert_equal [["s", true, false], ["x", false, true]], seen
      assert_equal "ab", h.app.input.value
      assert_equal 2, h.app.input.cursor
    end
  end

  def test_modified_string_keys_are_emitted_unchanged
    [{ ctrl: true }, { alt: true }, { ctrl: true, alt: true }].each do |mods|
      [" ", "\\", "é"].each do |char|
        i = Thaum::TextInput.new(value: "ab")
        emitted = []
        i.define_singleton_method(:emit) { |e| emitted << e }
        event = Thaum::KeyEvent.new(key: char, **mods)
        i.on_key(event)

        assert_equal [event], emitted, "#{mods} #{char.inspect} should propagate"
        assert_equal "ab", i.value
        assert_equal 2, i.cursor
      end
    end
  end

  def test_plain_and_shift_only_chars_still_insert
    run_app do |h|
      h.key("c").key("D", shift: true)

      assert_equal "abcD", h.app.input.value
      assert_empty h.app.keys
    end
  end
end
