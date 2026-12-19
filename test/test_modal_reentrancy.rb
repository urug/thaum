# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# show_modal, hide_modal and focus called from the on_blur / on_unmount of
# what a modal change is closing or covering.
class TestModalReentrancy < Minitest::Test
  # Logs its lifecycle; `on(:blur) { ... }` also runs a block in that hook.
  class Probe
    include Thaum::Sigil

    def initialize(name, log)
      @name  = name
      @log   = log
      @hooks = {}
    end

    def on(hook, &block)
      @hooks[hook] = block
      self
    end

    def on_mount   = record(:mount)
    def on_unmount = record(:unmount)
    def on_focus   = record(:focus)
    def on_blur    = record(:blur)
    def render(canvas:, theme:) = canvas.text(content: @name.to_s, fg: theme.fg)

    private

    def record(hook)
      @log << [hook, @name]
      @hooks[hook]&.call
    end
  end

  class ModalApp
    include Thaum::App

    attr_reader :log, :base, :other

    def initialize
      @log   = []
      @base  = Probe.new(:base, @log)
      @other = Probe.new(:other, @log)
    end

    def partition
      vertical do
        region(height: 1) { @base }
        region(height: 1) { @other }
      end
    end

    def modal(name) = Probe.new(name, @log)
    def show(sigil) = show_modal(sigil:, width: 5, height: 1)
  end

  def with_app
    Thaum::Test::Harness.run(ModalApp.new) do |h|
      h.app.log.clear
      yield h, h.app
    end
  end

  def assert_detached(sigil)
    refute sigil.thaum_mounted, "still mounted"
    assert_nil sigil.thaum_app
  end

  # --- hide_modal ---

  def test_hide_modal_from_on_blur_is_a_noop
    with_app do |h, app|
      a = app.modal(:a).on(:blur) { app.hide_modal }
      app.show(a)
      app.log.clear
      h.key(:escape)

      assert_equal [%i[blur a], %i[unmount a], %i[focus base]], app.log
      assert_nil app.thaum_modal_sigil
      assert_same app.base, app.focused_sigil
      assert_detached a
    end
  end

  def test_modal_shown_from_a_closing_modals_on_blur_stays_shown
    with_app do |h, app|
      b = app.modal(:b)
      a = app.modal(:a).on(:blur) { app.show(b) }
      app.show(a)
      app.log.clear
      h.key(:escape)

      assert_equal [%i[blur a], %i[mount b], %i[focus b], %i[unmount a]], app.log
      assert_same b, app.thaum_modal_sigil
      assert_nil app.focused_sigil
      assert_detached a

      h.key(:escape)

      assert_same app.base, app.focused_sigil, "focus from before the first modal comes back"
    end
  end

  def test_modal_that_reshows_itself_from_on_blur_stays_mounted
    with_app do |h, app|
      a = app.modal(:a)
      a.on(:blur) { app.show(a) }
      app.show(a)
      app.log.clear
      h.key(:escape)

      assert_equal [%i[blur a], %i[focus a]], app.log
      assert_same a, app.thaum_modal_sigil
      assert_same app, a.thaum_app
      assert_equal app.thaum_modal_rect, a.rect
    end
  end

  def test_focus_from_a_closing_modals_on_blur_wins_over_the_saved_focus
    assert_focus_from_closing_modal_wins(:blur)
  end

  def test_focus_from_a_closing_modals_on_unmount_wins_over_the_saved_focus
    assert_focus_from_closing_modal_wins(:unmount)
  end

  def assert_focus_from_closing_modal_wins(hook)
    with_app do |h, app|
      app.show(app.modal(:a).on(hook) { app.focus(app.other) })
      app.log.clear
      h.key(:escape)

      assert_same app.other, app.focused_sigil
      assert_equal([%i[focus other]], app.log.select { |(event, _)| event == :focus })

      # The stale saved focus must not come back with a later modal.
      app.show(app.modal(:b))
      h.key(:escape)

      assert_same app.other, app.focused_sigil
    end
  end

  # --- show_modal replacing a modal ---

  def test_hide_modal_from_a_replaced_modals_on_blur_is_a_noop
    assert_replacement_unaffected_by(:blur) { |app, _third| app.hide_modal }
  end

  def test_hide_modal_from_a_replaced_modals_on_unmount_is_a_noop
    assert_replacement_unaffected_by(:unmount) { |app, _third| app.hide_modal }
  end

  def test_show_modal_from_a_replaced_modals_on_blur_is_ignored
    assert_replacement_unaffected_by(:blur) { |app, third| app.show(third) }
  end

  def test_show_modal_from_a_replaced_modals_on_unmount_is_ignored
    assert_replacement_unaffected_by(:unmount) { |app, third| app.show(third) }
  end

  # Modal b replaces a, whose `hook` runs the block.
  def assert_replacement_unaffected_by(hook)
    with_app do |h, app|
      a, b, c = %i[a b c].map { |name| app.modal(name) }
      a.on(hook) { yield app, c }
      app.show(a)
      app.log.clear
      app.show(b)

      assert_equal [%i[blur a], %i[unmount a], %i[mount b], %i[focus b]], app.log
      assert_same b, app.thaum_modal_sigil
      assert_nil app.focused_sigil
      assert_detached a
      assert_detached c

      h.key(:escape)

      assert_same app.base, app.focused_sigil
    end
  end

  # --- show_modal covering the focused Sigil ---

  def test_show_modal_from_the_covered_sigils_on_blur_is_ignored
    with_app do |h, app|
      c = app.modal(:c)
      a = app.modal(:a)
      app.base.on(:blur) { app.show(c) }
      app.show(a)

      assert_equal [%i[blur base], %i[mount a], %i[focus a]], app.log
      assert_same a, app.thaum_modal_sigil
      assert_detached c

      h.key(:escape)

      assert_same app.base, app.focused_sigil
    end
  end

  def test_focus_from_the_covered_sigils_on_blur_is_ignored
    with_app do |h, app|
      app.base.on(:blur) { app.focus(app.other) }
      app.show(app.modal(:a))

      assert_equal [%i[blur base], %i[mount a], %i[focus a]], app.log

      h.key(:escape)

      assert_same app.base, app.focused_sigil
    end
  end
end
