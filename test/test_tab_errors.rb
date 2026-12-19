# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Tab when a focus callback or focus_order raises: the error is logged,
# App#on_key still runs, and focus stays consistent. Covers both Tab paths,
# with nothing focused (Dispatch) and bubbled from the focused Sigil (App).
class TestTabErrors < Minitest::Test
  class Field
    include Thaum::Sigil

    attr_reader :calls
    attr_accessor :raise_in

    def initialize = @calls = []
    def on_focus = record(:on_focus)
    def on_blur  = record(:on_blur)

    private

    def record(name)
      @calls << name
      raise "boom in #{name}" if Array(raise_in).include?(name)
    end
  end

  class FormApp
    include Thaum::App

    attr_reader :first, :second, :keys
    attr_accessor :raise_in_focus_order

    def initialize
      @first  = Field.new
      @second = Field.new
      @keys   = []
    end

    def partition
      vertical do
        region(height: 1) { @first }
        region(height: 1) { @second }
      end
    end

    def focus_order
      raise "boom in focus_order" if raise_in_focus_order

      [@first, @second]
    end

    def on_key(event) = @keys << event.key
  end

  # Starts with `first` focused.
  def with_app
    app = FormApp.new
    Thaum::Test::Harness.run(app) { |h| yield app, h }
  end

  def press_tab(harness) = capture_io { harness.key(:tab) }.last

  # --- nothing focused ---

  def test_unfocused_tab_survives_a_raising_on_focus
    with_app do |app, h|
      app.focus(nil)
      app.first.raise_in = :on_focus
      err = press_tab(h)

      assert_equal [:tab], app.keys
      assert_same app.first, h.focused
      assert_match(/unhandled exception in .*Field#on_focus: RuntimeError: boom in on_focus/, err)
    end
  end

  def test_unfocused_tab_survives_a_raising_focus_order
    with_app do |app, h|
      app.focus(nil)
      app.raise_in_focus_order = true
      err = press_tab(h)

      assert_equal [:tab], app.keys
      assert_nil h.focused
      assert_match(/unhandled exception in App#thaum_handle_tab_cycle: RuntimeError: boom in focus_order/, err)
    end
  end

  # --- bubbled from the focused Sigil ---

  def test_bubbled_tab_reaches_app_on_key_when_on_focus_raises
    with_app do |app, h|
      app.second.raise_in = :on_focus
      err = press_tab(h)

      assert_equal [:tab], app.keys
      assert_same app.second, h.focused
      assert_match(/unhandled exception in .*Field#on_focus: RuntimeError: boom in on_focus/, err)
    end
  end

  def test_bubbled_tab_reaches_app_on_key_when_focus_order_raises
    with_app do |app, h|
      app.raise_in_focus_order = true
      err = press_tab(h)

      assert_equal [:tab], app.keys
      assert_same app.first, h.focused
      assert_equal [:on_focus], app.first.calls
      assert_match(/unhandled exception in App#thaum_handle_tab_cycle: RuntimeError: boom in focus_order/, err)
    end
  end

  def test_next_sigil_gets_on_focus_when_the_previous_on_blur_raises
    with_app do |app, h|
      app.first.raise_in = :on_blur
      err = press_tab(h)

      assert_equal [:on_focus], app.second.calls
      assert_same app.second, h.focused
      assert_equal [:tab], app.keys
      assert_match(/unhandled exception in .*Field#on_blur: RuntimeError: boom in on_blur/, err)
    end
  end

  def test_both_errors_are_logged_when_on_blur_and_on_focus_raise
    with_app do |app, h|
      app.first.raise_in  = :on_blur
      app.second.raise_in = :on_focus
      err = press_tab(h)

      assert_match(/boom in on_blur/, err)
      assert_match(/boom in on_focus/, err)
    end
  end
end
