# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# summon is on Sigil and Octagram as well as App. Whoever summons is the
# overlay's opener: events the overlay passes on bubble to the opener and
# then up the opener's own chain, not straight to the App. Raw input
# still stops at the overlay.
class TestSummonOpener < Minitest::Test
  Ping = Thaum::Event.define(:tag)

  class RecordingSink
    attr_reader :lines

    def initialize = @lines = []
    def open = self
    def write(line) = (@lines << line) && nil
    def close = nil
  end

  # A focusable Sigil with the default handlers.
  class Field
    include Thaum::Sigil

    def initialize(name) = @name = name
    def inspect = "#<Field #{@name}>"
    def render(canvas:, theme:); end
  end

  # A Sigil that can summon and logs the events and keys that reach it.
  # With keep: false it passes events on with super.
  class Opener < Field
    attr_reader :log

    def initialize(name, keep: true)
      super(name)
      @keep = keep
      @log = []
    end

    def on_event(event)
      @log << [:opener, event.tag]
      super unless @keep
    end

    def on_key(event)
      @log << [:opener, event.key]
      super
    end
  end

  # An Octagram around one Sigil; logs the events that reach it.
  class Box
    include Thaum::Octagram

    attr_reader :log, :child

    def initialize(child)
      @child = child
      @log = []
    end

    def partition
      inner = child
      vertical { region(height: :fill) { inner } }
    end

    def on_event(event) = @log << [:box, event.tag]
  end

  class OpenerApp
    include Thaum::App

    attr_reader :log, :opener, :box

    def initialize(opener: Opener.new(:o))
      @log = []
      @opener = opener
      @box = Box.new(Field.new(:boxed))
    end

    def partition
      vertical do
        region(height: 1) { @opener }
        region(height: 1) { @box }
        region(height: :fill) { nil }
      end
    end

    def on_key(event)   = @log << [:app, event.key]
    def on_event(event) = @log << [:app, event.tag]
  end

  # The given Sigils on rows 0, 1, ...; logs the events that reach it.
  class ListOverlay
    include Thaum::Overlay

    attr_reader :items, :log

    def initialize(*items)
      @items = items
      @log = []
    end

    def partition
      list = items
      vertical do
        list.each { |item| region(height: 1) { item } }
        region(height: :fill) { nil }
      end
    end

    def on_event(event)
      @log << [:overlay, event.tag]
      super
    end

    # Stands in for the user picking a value in the overlay: conclude is
    # private, so the overlay concludes itself through its own method.
    def answer(value) = conclude(value)
  end

  def setup
    Thaum::Log.sink = (@sink = RecordingSink.new)
  end

  def teardown
    Thaum::Log.sink = nil
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 6, &)

  def test_a_sigil_summons_an_overlay
    app = OpenerApp.new
    harness(app) do |h|
      x = Field.new(:x)
      overlay = ListOverlay.new(x)

      assert_same overlay, app.opener.summon(overlay)
      assert_equal [overlay], app.thaum_overlays
      assert_same x, h.focused
    end
  end

  def test_the_handlers_run_when_an_overlay_a_sigil_summoned_ends
    app = OpenerApp.new
    harness(app) do |h|
      got = []
      overlay = app.opener.summon(ListOverlay.new(Field.new(:x))) { |on| on.conclude { |v| got << v } }
      overlay.answer(7)

      assert_equal [7], got
      assert_same app.opener, h.focused
    end
  end

  def test_an_event_from_the_overlay_reaches_its_opener_sigil_and_not_the_app
    app = OpenerApp.new
    harness(app) do
      x = Field.new(:x)
      app.opener.summon(ListOverlay.new(x))
      x.emit(Ping.new(tag: :hello))

      assert_equal [%i[opener hello]], app.opener.log
      assert_empty app.log
    end
  end

  # As docs/overlays.md warns: a Button opener would be pressed again.
  def test_a_key_the_overlay_passes_on_reaches_the_opener_sigils_own_on_key
    app = OpenerApp.new
    harness(app) do |h|
      overlay = ListOverlay.new(Field.new(:x))
      overlay.define_singleton_method(:on_key) { |event| emit(event) }
      app.opener.summon(overlay)
      h.key("q")

      assert_equal [[:opener, "q"]], app.opener.log
    end
  end

  def test_an_opener_sigil_that_passes_the_event_on_sends_it_up_its_own_chain
    app = OpenerApp.new(opener: Opener.new(:o, keep: false))
    harness(app) do
      x = Field.new(:x)
      app.opener.summon(ListOverlay.new(x))
      x.emit(Ping.new(tag: :hello))

      assert_equal [%i[opener hello]], app.opener.log
      assert_equal [%i[app hello]], app.log
    end
  end

  def test_an_octagram_can_summon_and_hears_the_overlays_events
    app = OpenerApp.new
    harness(app) do
      x = Field.new(:x)
      app.box.summon(ListOverlay.new(x))
      x.emit(Ping.new(tag: :hello))

      assert_equal [%i[box hello]], app.box.log
      assert_empty app.log
    end
  end

  def test_an_overlay_can_summon_another_and_hears_its_events
    app = OpenerApp.new
    harness(app) do |h|
      outer = app.summon(ListOverlay.new(Field.new(:x)))
      y = Field.new(:y)
      inner = outer.summon(ListOverlay.new(y))

      assert_same y, h.focused
      y.emit(Ping.new(tag: :hello))

      assert_equal [%i[overlay hello]], inner.log.take(1)
      assert_equal [%i[overlay hello]], outer.log
      assert_equal [%i[app hello]], app.log
    end
  end

  # Emits a Ping from on_unmount, as its overlay ends.
  class Farewell < Field
    def on_unmount = emit(Ping.new(tag: :bye))
  end

  def test_an_event_emitted_from_on_unmount_in_a_dismissed_overlay_reaches_the_app_that_opened_it
    app = OpenerApp.new
    harness(app) do
      overlay = app.summon(ListOverlay.new(Farewell.new(:f)))
      overlay.dismiss

      assert_equal [%i[overlay bye]], overlay.log
      assert_equal [%i[app bye]], app.log
    end
  end

  def test_an_event_emitted_from_on_unmount_in_a_dismissed_overlay_reaches_the_sigil_that_opened_it
    app = OpenerApp.new
    harness(app) do
      overlay = app.opener.summon(ListOverlay.new(Farewell.new(:f)))
      overlay.dismiss

      assert_equal [%i[overlay bye]], overlay.log
      assert_equal [%i[opener bye]], app.opener.log
      assert_empty app.log
    end
  end

  def test_raw_keys_still_stop_at_an_overlay_a_sigil_summoned
    app = OpenerApp.new
    harness(app) do |h|
      app.opener.summon(ListOverlay.new(Field.new(:x)))
      h.key("q")

      assert_empty app.opener.log
      assert_empty app.log
    end
  end

  def test_an_overlay_that_passes_tab_to_the_overlay_that_summoned_it_moves_focus_once
    app = OpenerApp.new
    harness(app) do |h|
      outer = app.summon(ListOverlay.new(Field.new(:x)))
      a = Field.new(:a)
      b = Field.new(:b)
      inner = outer.summon(ListOverlay.new(a, b, Field.new(:c)))
      inner.define_singleton_method(:on_key) { |event| emit(event) }
      h.key(:tab)

      assert_same b, h.focused
    end
  end

  def test_summoning_from_a_sigil_that_is_not_in_a_tree_opens_nothing
    app = OpenerApp.new
    harness(app) do |h|
      loose = Field.new(:loose)
      overlay = ListOverlay.new(Field.new(:x))

      assert_same overlay, loose.summon(overlay)
      assert_empty app.thaum_overlays
      assert_same app.opener, h.focused
      assert(@sink.lines.any? { |line| line.include?("summon") }, @sink.lines.inspect)
    end
  end
end
