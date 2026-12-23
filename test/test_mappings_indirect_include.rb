# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Each Thaum mixin's `included` extends the class that includes it directly,
# as in 0.5. Ruby runs a module's `included` only for its direct includer,
# so a class that includes Thaum through the user's own module gets no
# key_mapping / event_mapping (or rerenders_on, .run, pages) unless that
# module forwards them. Such a class still runs: delivery treats it as having
# no mappings. Thaum installs no hooks on user modules.
class TestMappingsIndirectInclude < Minitest::Test
  module SigilBase
    include Thaum::Sigil

    def render(canvas:, theme:); end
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

  # Records an `included { }` block and runs it on each includer, the way
  # ActiveSupport::Concern does.
  module ConcernStyle
    def self.included(base = nil, &block)
      return @included_block = block if base.nil?

      super(base)
      base.class_eval(&@included_block) if @included_block
    end

    include Thaum::Sigil

    included do
      def from_concern = true
    end

    def render(canvas:, theme:); end
  end

  # Forwards the declarations itself, as docs/mappings.md tells module authors to.
  module ForwardingBase
    include Thaum::Sigil

    def self.included(base) = base.extend(Thaum::Concerns::Mappings)

    def render(canvas:, theme:); end
  end

  # Included after the Thaum module, so its handlers override Thaum's.
  module Logged
    def log = (@log ||= [])
    def on_key(event) = log << [:on_key, event.key]
    def on_event(event) = log << [:on_event, event.class]
  end

  class PlainLeaf
    include SigilBase
    include Logged
  end

  class ConcernLeaf
    include ConcernStyle
    include Logged
  end

  class ForwardedLeaf
    include ForwardingBase
    include Logged

    key_mapping "m" => :mapped

    private

    def mapped = log << :mapped
  end

  # No mappings anywhere: worked before key_mapping existed, must still work.
  class PlainApp
    include AppBase
    include Logged

    attr_accessor :body

    def initialize(body) = @body = body

    def partition
      content = body
      vertical { region(height: 1) { content } }
    end
  end

  Ping = Thaum::Event.define(:n)

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 20, rows: 4, &)

  def test_an_app_and_sigil_including_thaum_through_a_module_get_on_key_and_on_event
    leaf = PlainLeaf.new
    app = PlainApp.new(leaf)
    harness(app) do |h|
      assert_same leaf, h.focused
      h.key("x")
      h.app.thaum_deliver_event(Ping.new(n: 1))
    end

    assert_equal [[:on_key, "x"]], leaf.log
    assert_equal [[:on_event, Ping]], app.log
  end

  def test_a_concern_style_included_block_after_include_thaum_sigil_loads_and_runs
    leaf = ConcernLeaf.new
    assert leaf.from_concern
    harness(PlainApp.new(leaf)) { |h| h.key("x") }

    assert_equal [[:on_key, "x"]], leaf.log
  end

  class IndirectForm
    include OctagramBase

    attr_reader :a, :b

    def initialize
      @a = Thaum::Button.new(label: "a")
      @b = Thaum::Button.new(label: "b")
    end

    def partition
      a = @a
      b = @b
      vertical do
        region(height: 1) { a }
        region(height: 1) { b }
      end
    end
  end

  def test_an_octagram_including_thaum_through_a_module_takes_focus_and_passes_keys
    form = IndirectForm.new
    app = PlainApp.new(form)
    harness(app) do |h|
      app.focus(form.b)
      h.key(:down)
      h.key("x")

      assert_same form.b, h.focused
      refute form.focus_group?
    end

    assert_equal [%i[on_key down], [:on_key, "x"]], app.log
  end

  def test_a_module_that_forwards_mappings_gives_its_includers_working_mappings
    leaf = ForwardedLeaf.new
    harness(PlainApp.new(leaf)) do |h|
      h.key("m")
      h.key("x")
    end

    assert_equal [:mapped, [:on_key, "x"]], leaf.log
  end

  def test_module_objects_do_not_get_mappings
    [Thaum::Sigil, Thaum::Octagram, Thaum::App, Thaum::Overlay, Thaum::Codex,
     SigilBase, OctagramBase, AppBase, OverlayBase, CodexBase, ConcernStyle, ForwardingBase].each do |mod|
      refute_respond_to mod, :key_mapping, mod.name
      refute_respond_to mod, :event_mapping, mod.name
    end
  end

  def test_a_class_including_thaum_through_a_module_gets_no_mappings
    [PlainLeaf, PlainApp, Class.new { include OctagramBase }, Class.new { include OverlayBase }].each do |klass|
      refute_respond_to klass, :key_mapping
    end
  end
end
