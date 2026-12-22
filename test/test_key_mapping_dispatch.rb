# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Every framework delivery path (focused Sigil, bubbling through Octagrams
# and the App, the keyboard root with nothing focused, overlays, queued
# Action results) goes through key_mapping / event_mapping before on_key /
# on_event.
class TestKeyMappingDispatch < Minitest::Test
  ResultEvent = Thaum::Event.define(:value)

  class Field
    include Thaum::Sigil

    def initialize(name) = @name = name
    def inspect = "#<Field #{@name}>"
    def render(canvas:, theme:); end
  end

  # Maps "m"; "r" falls through to on_key, which logs and emits by default.
  class MappedField < Field
    attr_reader :log

    key_mapping "m" => :mapped, "r" => :fall_through

    def initialize(name, log)
      super(name)
      @log = log
    end

    def on_key(event)
      @log << [:field_on_key, event.key]
      super
    end

    private

    def mapped = @log << :field_mapped
    def fall_through(event) = on_key(event)
  end

  class Fetch
    include Thaum::Action

    def run(value) = emit(ResultEvent.new(value:))
  end

  class BaseApp
    include Thaum::App

    attr_reader :log
    attr_accessor :body

    def initialize(body = nil)
      @log = []
      @body = body
    end

    def partition
      content = body
      vertical do
        region(height: 1) { content }
        region(height: :fill) { nil }
      end
    end

    def on_key(event) = @log << [:app_on_key, event.key]
    def on_event(event) = @log << [:app_on_event, event.class]
  end

  class MappedApp < BaseApp
    key_mapping "ctrl+a" => :select_all, "q" => :q_pressed, tab: :tabbed, "g" => :go
    event_mapping ResultEvent => :got_result

    attr_reader :focused_at_tab

    private

    def select_all = @log << :app_select_all
    def q_pressed = @log << :app_q
    def go = Fetch.run(42)
    def got_result(event) = @log << [:app_result, event.value]

    def tabbed
      @focused_at_tab = focused_sigil
      @log << :app_tab
    end
  end

  class FallThroughApp < BaseApp
    key_mapping "r" => :app_r

    private

    def app_r = @log << :app_r
  end

  class MappedOctagram
    include Thaum::Octagram

    attr_reader :log

    key_mapping "o" => :octa

    def initialize(child, log)
      @child = child
      @log = log
    end

    def partition
      child = @child
      vertical { region(height: 1) { child } }
    end

    private

    def octa = @log << :octagram_mapped
  end

  class PlainOverlay
    include Thaum::Overlay

    def initialize(*items) = @items = items

    def partition
      list = @items
      vertical do
        list.each { |item| region(height: 1) { item } }
        region(height: :fill) { nil }
      end
    end
  end

  # Passes every key it gets on to its opener.
  class PassOnOverlay < PlainOverlay
    def on_key(event) = emit(event)
  end

  # Summons PassOnOverlay on "s"; maps "p" itself.
  class OpenerField < MappedField
    key_mapping "s" => :summon_overlay, "p" => :passed_on

    private

    def summon_overlay = summon(PassOnOverlay.new(Field.new(:in_overlay)))
    def passed_on = @log << :opener_mapped
  end

  class ConfirmOverlay < PlainOverlay
    key_mapping "y" => :answer_yes

    def answer_yes = conclude(:yes)
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 20, rows: 4, &)

  def summon_logged(app, overlay)
    got = []
    app.summon(overlay) do |on|
      on.conclude { |value| got << [:concluded, value] }
      on.dismiss  { got << :dismissed }
    end
    got
  end

  def test_a_focused_sigils_mapping_fires_and_an_unmapped_key_bubbles_to_the_app
    log = []
    field = MappedField.new(:a, log)
    app = BaseApp.new(field)
    harness(app) do |h|
      assert_same field, h.focused
      h.key("m")
      h.key("x")
    end

    assert_equal [:field_mapped, [:field_on_key, "x"]], log
    assert_equal [[:app_on_key, "x"]], app.log
  end

  def test_an_octagram_mapping_fires_for_a_key_its_child_passes_up
    log = []
    app = BaseApp.new(MappedOctagram.new(Field.new(:a), log))
    harness(app) do |h|
      h.key("o")
      h.key("p")
    end

    assert_equal [:octagram_mapped], log
    assert_equal [[:app_on_key, "p"]], app.log
  end

  def test_an_app_mapping_fires_with_nothing_focused
    app = MappedApp.new(Thaum::Text.new(content: "t"))
    harness(app) do |h|
      assert_nil h.focused
      h.key("q")
      h.key("x")
    end

    assert_equal [:app_q, [:app_on_key, "x"]], app.log
  end

  def test_an_app_ctrl_a_mapping_fires_while_a_text_input_is_focused
    input = Thaum::TextInput.new
    app = MappedApp.new(input)
    harness(app) do |h|
      assert_same input, h.focused
      h.key("a", ctrl: true)
    end

    assert_equal [:app_select_all], app.log
    assert_equal "", input.value
  end

  def test_an_app_mapping_does_not_fire_while_an_overlay_holds_the_keyboard
    app = MappedApp.new(Field.new(:a))
    harness(app) do |h|
      summon_logged(app, PlainOverlay.new(Field.new(:x)))
      h.key("q")
      h.key("a", ctrl: true)
    end

    assert_empty app.log
  end

  def test_an_overlay_mapping_fires_and_a_plain_escape_still_dismisses
    app = MappedApp.new(Field.new(:a))
    harness(app) do |h|
      got = summon_logged(app, ConfirmOverlay.new(Field.new(:x)))
      h.key(:escape)

      assert_equal [:dismissed], got

      got = summon_logged(app, ConfirmOverlay.new(Field.new(:y)))
      h.key("y")

      assert_equal [%i[concluded yes]], got
    end
    assert_empty app.log
  end

  def test_tab_cycles_focus_before_the_app_mapping_sees_tab
    first = Field.new(:a)
    second = Field.new(:b)
    app = MappedApp.new
    app.define_singleton_method(:partition) do
      vertical do
        region(height: 1) { first }
        region(height: 1) { second }
      end
    end
    harness(app) do |h|
      assert_same first, h.focused
      h.key(:tab)

      assert_same second, h.focused
    end

    assert_same second, app.focused_at_tab
    assert_equal [:app_tab], app.log
  end

  def test_an_action_result_event_matches_an_app_event_mapping
    app = MappedApp.new(Thaum::Text.new(content: "t"))
    harness(app) { |h| h.key("g") }

    assert_equal [[:app_result, 42]], app.log
  end

  def test_a_focused_sigils_handler_falling_through_reaches_its_on_key_then_the_app_mapping
    log = []
    field = MappedField.new(:a, log)
    app = FallThroughApp.new(field)
    harness(app) { |h| h.key("r") }

    assert_equal [[:field_on_key, "r"]], log
    assert_equal [:app_r], app.log
  end

  def test_a_key_an_overlay_passes_on_hits_its_openers_key_mapping
    log = []
    opener = OpenerField.new(:opener, log)
    app = MappedApp.new(opener)
    harness(app) do |h|
      h.key("s")

      refute_same opener, h.focused
      h.key("p")
      h.key("x")
    end

    assert_equal [:opener_mapped, [:field_on_key, "x"]], log
    assert_equal [[:app_on_key, "x"]], app.log
  end
end
