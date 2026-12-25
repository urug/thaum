# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# A node's render runs once per frame, and when frames happen is not
# promised, so render is safe to repeat. It may record what it drew (its
# size, a clamped scroll position), but while the App is painting an emit,
# a summon, an after / every or a request_redraw made from any node's render
# warns and does nothing.
class TestRenderSideEffects < Minitest::Test
  Pinged = Thaum::Event.define(:from)

  # Runs `effect` (if set) each time it renders, after drawing.
  class Probe
    include Thaum::Sigil

    attr_accessor :effect

    def render(canvas:, theme:)
      canvas.text(content: "probe", fg: theme.fg)
      effect&.call(self)
    end
  end

  # An Octagram whose background render runs `effect` (if set).
  class Frame
    include Thaum::Octagram

    attr_accessor :effect

    def initialize
      @inner = Thaum::Text.new(content: "inner")
    end

    def partition
      vertical { region(height: :fill) { @inner } }
    end

    def render(canvas:, theme:)
      canvas.text(content: "frame", fg: theme.fg)
      effect&.call(self)
    end
  end

  class Popup
    include Thaum::Overlay

    def partition
      vertical { region(height: 1) { Thaum::Text.new(content: "popup") } }
    end
  end

  # Records the size it was drawn at, as LogView records canvas.height.
  class Measured
    include Thaum::Sigil

    attr_reader :height, :renders

    def initialize = (@renders = 0)

    def render(canvas:, theme:)
      @renders += 1
      @height = canvas.height
      canvas.text(content: "h=#{@height}", fg: theme.fg)
    end
  end

  class HostApp
    include Thaum::App

    attr_reader :probe, :frame, :measured, :events

    def initialize
      @probe = Probe.new
      @frame = Frame.new
      @measured = Measured.new
      @events = []
    end

    def partition
      vertical do
        region(height: 1) { @probe }
        region(height: 3) { @frame }
        region(height: :fill) { @measured }
      end
    end

    def on_event(event) = @events << event
  end

  NODES = { sigil: :probe, octagram: :frame }.freeze

  NODES.each do |kind, reader|
    # --- emit ---

    define_method(:"test_emit_from_#{kind}_render_warns_and_is_dropped") do
      assert_emit_dropped(reader)
    end

    # --- summon: the node's own, and the App's ---

    define_method(:"test_summon_from_#{kind}_render_warns_and_opens_nothing") do
      assert_summon_refused(reader, ->(n, popup, blk) { n.summon(popup, &blk) })
    end

    define_method(:"test_app_summon_from_#{kind}_render_warns_and_opens_nothing") do
      assert_summon_refused(reader, ->(n, popup, blk) { n.thaum_app.summon(popup, &blk) })
    end

    # --- after / every: the node's own, and the App's ---

    %i[after every].each do |verb|
      define_method(:"test_#{verb}_from_#{kind}_render_warns_and_returns_a_cancelled_timer") do
        assert_timer_refused(reader, verb, owner: :node)
      end

      define_method(:"test_app_#{verb}_from_#{kind}_render_warns_and_returns_a_cancelled_timer") do
        assert_timer_refused(reader, verb, owner: :app)
      end
    end

    # --- asking for a frame (Octagram has no request_redraw of its own; Panel calls the App's) ---

    define_method(:"test_request_redraw_from_#{kind}_render_warns_and_asks_for_no_frame") do
      assert_redraw_refused(reader)
    end
  end

  # --- recording what was drawn still works ---

  def test_render_may_record_what_it_drew
    Thaum::Test::Harness.run(HostApp.new, cols: 20, rows: 10) do |h|
      err = capture_io do
        h.app.request_redraw
        h.tick
        h.resize(20, 12)
      end.last

      assert_equal 8, h.app.measured.height, "render did not record its canvas height"
      assert_includes h.text, "h=8"
      refute_match(/called from render/, err)
      # Outside a frame the guard is off again: the same calls take effect.
      h.app.request_redraw
      assert_predicate h.app, :thaum_dirty?
    end
  end

  # The guard is about who is running (a render), not about the receiver:
  # a node that has never mounted has no App to ask, yet a render that
  # schedules on it would add one timer per frame. Outside render such a
  # node still schedules, and its timers start when it mounts.
  def test_a_timer_scheduled_from_render_on_a_never_mounted_node_is_refused
    Thaum::Test::Harness.run(HostApp.new) do |h|
      spare = Probe.new
      timers = []
      err = paint_with(h, h.app.probe) { |_n| timers << spare.after(0.05) { nil } }

      assert(timers.all?(&:cancelled?), "a timer scheduled from render on a never-mounted node was live")
      assert_match(/#{Regexp.escape(Probe.name)}#after scheduled nothing: called from render/, err)
      refute_predicate spare.after(0.05) { nil }, :cancelled?
    end
  end

  # An Action's writes run on a pool thread, and its redraws_on writer asks
  # for a frame from there; a paint under way on the main thread must not
  # refuse it, nor a timer scheduled from that thread.
  def test_calls_from_another_thread_during_a_paint_take_effect
    Thaum::Test::Harness.run(HostApp.new) do |h|
      timers = []
      err = paint_with(h, h.app.probe) do |n|
        Thread.new do
          n.request_redraw
          timers << n.after(60) { nil }
        end.join
      end

      assert_predicate h.app, :thaum_dirty?, "a redraw asked for from another thread was refused"
      refute timers.first.cancelled?, "a timer scheduled from another thread was cancelled"
      refute_match(/called from render/, err)
    end
  end

  private

  # Arms `node`'s render with `effect`, draws one frame, disarms it, and
  # returns what went to stderr.
  def paint_with(harness, node, &effect)
    harness.app.thaum_clear_dirty
    capture_io do
      node.effect = effect
      harness.app.request_redraw
      harness.tick(delta: 0.0)
      node.effect = nil
    end.last
  end

  def assert_emit_dropped(reader)
    Thaum::Test::Harness.run(HostApp.new) do |h|
      node = h.app.public_send(reader)
      err = paint_with(h, node) { |n| n.emit(Pinged.new(from: reader)) }

      assert_empty h.app.events, "an emit from render reached the App"
      assert_match(/#{Regexp.escape(node.class.name)}#emit dropped .*Pinged: called from render/, err)
    end
  end

  def assert_redraw_refused(reader)
    Thaum::Test::Harness.run(HostApp.new) do |h|
      node = h.app.public_send(reader)
      err = paint_with(h, node) { |n| n.respond_to?(:request_redraw) ? n.request_redraw : n.thaum_app.request_redraw }

      refute_predicate h.app, :thaum_dirty?, "a request_redraw from render asked for another frame"
      assert_match(/request_redraw asked for no frame: called from render/, err)
    end
  end

  def assert_summon_refused(reader, summon)
    Thaum::Test::Harness.run(HostApp.new) do |h|
      node = h.app.public_send(reader)
      popup = Popup.new
      block_ran = false
      returned = []
      err = paint_with(h, node) do |n|
        returned << summon.call(n, popup, proc { block_ran = true })
      end

      assert_empty h.app.thaum_overlays, "a summon from render opened an overlay"
      refute block_ran, "the summon block ran"
      assert_same popup, returned.first
      assert_match(/#{Regexp.escape(Popup.name)} was not opened: called from render/, err)
    end
  end

  def assert_timer_refused(reader, verb, owner:)
    Thaum::Test::Harness.run(HostApp.new) do |h|
      node = h.app.public_send(reader)
      fired = 0
      timers = []
      err = paint_with(h, node) do |n|
        scheduler = owner == :app ? n.thaum_app : n
        timers << scheduler.public_send(verb, 0.05) { fired += 1 }
      end
      h.tick(delta: 0.2)

      refute_empty timers
      assert(timers.all?(&:cancelled?), "a timer scheduled from render was live")
      assert_equal 0, fired, "a timer scheduled from render ran"
      owner_class = owner == :app ? HostApp : node.class
      assert_match(/#{Regexp.escape(owner_class.name)}##{verb} scheduled nothing: called from render/, err)
    end
  end
end
