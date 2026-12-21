# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Ruby's `included` fires only for the module's direct includer, so a user
# module that includes a Thaum mixin must still pass the class-level
# declarations (key_mapping, event_mapping, rerenders_on, .run, pages) on
# to every class that includes it, however many modules deep.
class TestMappingsIndirectInclude < Minitest::Test
  module SigilBase
    include Thaum::Sigil

    def render(canvas:, theme:); end
  end

  # Two modules deep, and with its own `included` that does not call super.
  module SigilDeep
    include SigilBase

    def self.included(base)
      base.instance_variable_set(:@sigil_deep_included, true)
    end
  end

  module OctagramBase
    include Thaum::Octagram
  end

  module AppBase
    include Thaum::App
  end

  module OverlayBase
    include Thaum::Overlay
  end

  module CodexBase
    include Thaum::Codex
  end

  class Leaf
    include SigilBase

    rerenders_on :label
    key_mapping "m" => :mapped

    attr_reader :log

    def initialize = @log = []

    def on_key(event)
      @log << [:on_key, event.key]
      super
    end

    private

    def mapped = @log << :mapped
  end

  class DeepLeaf
    include SigilDeep

    key_mapping "d" => :hit

    def hit = @hit = true
    def hit? = @hit
  end

  class Box
    include OctagramBase

    key_mapping "o" => :octa

    attr_reader :log

    def initialize(child)
      @child = child
      @log = []
    end

    def partition
      child = @child
      vertical { region(height: 1) { child } }
    end

    private

    def octa = @log << :octa
  end

  class Dialog
    include OverlayBase

    key_mapping "y" => :answer_yes

    def answer_yes = conclude(:yes)

    def partition = vertical { region(height: 1) { DeepLeaf.new } }
  end

  class Book
    include CodexBase

    page(:one) { Leaf.new }
  end

  class MappedApp
    include AppBase

    key_mapping "q" => :q_pressed

    attr_reader :log, :body

    def initialize(body)
      @body = body
      @log = []
    end

    def partition
      content = body
      vertical { region(height: 1) { content } }
    end

    def on_key(event) = @log << [:app_on_key, event.key]

    private

    def q_pressed = @log << :app_q
  end

  # No mappings anywhere: worked before key_mapping existed, must still work.
  class PlainApp
    include AppBase

    attr_reader :log

    def initialize = @log = []
    def partition = vertical { region(height: 1) { Thaum::Text.new(content: "t") } }
    def on_key(event) = @log << [:on_key, event.key]
    def on_event(event) = @log << [:on_event, event.class]
  end

  Ping = Thaum::Event.define(:n)

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 20, rows: 4, &)

  def test_class_level_declarations_reach_a_class_including_a_user_module
    assert_respond_to Leaf, :key_mapping
    assert_respond_to Leaf, :event_mapping
    assert_respond_to Leaf, :rerenders_on
    assert_respond_to Box, :key_mapping
    assert_respond_to Dialog, :key_mapping
    assert_respond_to MappedApp, :key_mapping
    assert_respond_to MappedApp, :run
    assert_respond_to Book, :key_mapping
    assert_equal [:one], Book.page_names
  end

  def test_they_reach_through_two_modules_whose_own_included_skips_super
    assert_respond_to DeepLeaf, :key_mapping
    assert_respond_to DeepLeaf, :rerenders_on
    assert DeepLeaf.instance_variable_get(:@sigil_deep_included)
  end

  def test_module_objects_do_not_get_class_level_declarations
    [Thaum::Sigil, Thaum::Octagram, Thaum::App, Thaum::Overlay, Thaum::Codex,
     SigilBase, SigilDeep, OctagramBase, AppBase, OverlayBase, CodexBase].each do |mod|
      refute_respond_to mod, :key_mapping, mod.name
      refute_respond_to mod, :event_mapping, mod.name
    end
  end

  def test_mapped_keys_fire_through_the_harness
    leaf = Leaf.new
    app = MappedApp.new(Box.new(leaf))
    harness(app) do |h|
      assert_same leaf, h.focused
      h.key("m")
      h.key("o")
      h.key("q")
      h.key("x")
    end

    assert_equal [:mapped, [:on_key, "o"], [:on_key, "q"], [:on_key, "x"]], leaf.log
    assert_equal [:octa], app.body.log
    assert_equal [:app_q, [:app_on_key, "x"]], app.log
  end

  def test_an_overlay_mapping_fires_when_overlay_is_included_through_a_module
    app = MappedApp.new(Thaum::Text.new(content: "t"))
    got = []
    harness(app) do |h|
      app.summon(Dialog.new) { |on| on.conclude { |value| got << value } }
      h.key("y")
    end

    assert_equal [:yes], got
  end

  def test_an_unmapped_app_through_a_module_still_gets_on_key_and_on_event
    app = PlainApp.new
    harness(app) do |h|
      h.key("x")
      h.app.thaum_deliver_event(Ping.new(n: 1))
    end

    assert_equal [[:on_key, "x"], [:on_event, Ping]], app.log
  end
end
