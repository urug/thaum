# frozen_string_literal: true

require_relative "codex_fixtures"

# A Codex that turns from its own on_decree: the turn is announced once the
# decree has reached every node, and delivery is not cut short.
class TestCodexTurnFromDecree < Minitest::Test
  include CodexFixtures

  # Turns to the page the decree names.
  class DecreedBook < CodexFixtures::Book
    attr_reader :log

    def initialize(log = [])
      super()
      @log = log
    end

    def on_decree(decree)
      @log << :codex_decree
      turn_to(page: decree[:page]) if decree[:page]
    end

    def on_turned(from:, to:)
      @log << [:on_turned, from, to]
      super
    end
  end

  # Records the decrees it receives.
  class Listener < CodexFixtures::Label
    attr_reader :decrees

    def initialize(label, log)
      super(label)
      @log = log
      @decrees = []
    end

    def on_decree(decree)
      @log << :"#{label}_decree"
      @decrees << decree
    end
  end

  # The Codex in the App's tree and a Listener in an Overlay summoned at
  # startup. A decree reaches the App's tree before any Overlay, so the
  # Listener is delivered after the Codex; siblings' order is not promised,
  # so a sibling of the Codex would not be.
  class ListenerApp < CodexFixtures::BookApp
    attr_reader :log, :after

    def initialize(codex)
      super
      @log   = codex.log
      @after = Listener.new("after", @log)
    end

    def on_mount = summon_after

    def on_event(event)
      @log << [:event, event.from, event.to] if event.is_a?(Thaum::Codex::TurnedEvent)
      super
    end

    private

    def summon_after = summon(TestSupport::PlacedOverlay.new(@after, y: 7))
  end

  # The Listener beside the Codex, in the same startup mount pass. Siblings'
  # order is not promised, so it may mount before or after the Codex.
  class SiblingListenerApp < ListenerApp
    def on_mount; end

    def partition
      vertical do
        region(height: 1)     { @chrome }
        region(height: :fill) { @codex }
        region(height: 1)     { @after }
      end
    end
  end

  # A second turning Codex beside the first, so the second's turn mounts a
  # page while the delivery is still under way, with the Overlay's Listener
  # still to come.
  class TwoBookApp < ListenerApp
    def initialize(codex)
      super
      @second = DecreedBook.new(@log)
    end

    def partition
      vertical do
        region(height: 1) { @chrome }
        region(height: 3) { @codex }
        region(height: 3) { @second }
      end
    end
  end

  # Queues a block with thaum_after_decree from its on_decree.
  class Deferrer < CodexFixtures::Label
    def initialize(log)
      super("deferrer")
      @log = log
    end

    def on_decree(_decree)
      @log << :deferrer_decree
      @thaum_app.thaum_after_decree(self) { @log << :deferred }
    end
  end

  # The Deferrer in the App's tree, the turning Codex in an Overlay above
  # it, and the Listener in a second Overlay above that: the delivery
  # reaches them in that order, as it goes layer by layer.
  class DeferrerApp < ListenerApp
    def partition
      vertical do
        region(height: 1)     { @deferrer ||= Deferrer.new(@log) }
        region(height: :fill) { nil }
      end
    end

    def on_mount
      summon(TestSupport::PlacedOverlay.new(@codex, height: 3, y: 2))
      summon_after
    end
  end

  def turns_of(app) = app.turned_events.map { |e| [e.from, e.to] }

  def run_listener_app(codex = DecreedBook.new, &)
    Thaum::Test::Harness.run(ListenerApp.new(codex), cols: 30, rows: 8, &)
  end

  def test_turn_from_on_decree_shows_the_page_and_announces_it
    run_listener_app do |h|
      h.app.change_decree(page: :two)
      h.tick

      codex = h.app.codex

      assert_equal :two, codex.current_page_name
      assert_includes h.text, "page:two"
      assert_equal [:one], codex.history
      assert_equal [%i[one two]], codex.turns
      assert_equal [%i[one two]], turns_of(h.app)
    end
  end

  def test_delivery_reaches_nodes_after_the_turning_codex
    run_listener_app do |h|
      h.app.change_decree(page: :two)

      assert_equal [{ page: :two }], h.app.after.decrees
    end
  end

  def test_turn_is_announced_after_delivery_finishes
    run_listener_app do |h|
      h.app.change_decree(page: :two)

      assert_equal [:codex_decree, :after_decree, %i[on_turned one two], %i[event one two]],
                   h.app.log.grep_v(:one_decree)
    end
  end

  def test_an_overlay_still_gets_the_decree
    run_listener_app do |h|
      listener = Listener.new("overlay", h.app.log)
      h.app.summon(TestSupport::PlacedOverlay.new(listener, width: 10, height: 3))
      h.app.change_decree(page: :two)

      assert_equal [{ page: :two }], listener.decrees
    end
  end

  def test_a_later_turn_announces_only_itself
    run_listener_app do |h|
      h.app.change_decree(page: :two)
      h.app.codex.turn_to(page: :three)

      assert_equal [%i[one two], %i[two three]], turns_of(h.app)
    end
  end

  def test_turn_from_the_decree_handed_over_at_mount_is_announced
    app = SiblingListenerApp.new(DecreedBook.new)
    app.change_decree(page: :two)
    Thaum::Test::Harness.run(app, cols: 30, rows: 8) do |h|
      h.tick

      assert_equal :two, app.codex.current_page_name
      assert_includes h.text, "page:two"
      assert_equal [%i[one two]], turns_of(app)
      # The turn is announced once the whole mount pass has its decree; the
      # Codex and the Listener, siblings, get it in either order.
      log = app.log.grep_v(:one_decree)

      assert_equal %i[after_decree codex_decree], log.first(2).sort_by(&:inspect)
      assert_equal [%i[on_turned one two], %i[event one two]], log.drop(2)
    end
  end

  def test_turns_of_two_codexes_are_announced_after_the_whole_delivery
    Thaum::Test::Harness.run(TwoBookApp.new(DecreedBook.new), cols: 30, rows: 10) do |h|
      h.app.change_decree(page: :two)

      assert_equal [:codex_decree, :codex_decree, :after_decree,
                    %i[on_turned one two], %i[event one two], %i[on_turned one two], %i[event one two]],
                   h.app.log.grep_v(:one_decree)
    end
  end

  # A page mounted mid-delivery gets the decree through thaum_deliver_decree;
  # that nested hand-over must not run what an earlier node queued.
  def test_after_decree_waits_out_a_page_mounted_mid_delivery
    Thaum::Test::Harness.run(DeferrerApp.new(DecreedBook.new), cols: 30, rows: 8) do |h|
      h.app.change_decree(page: :two)

      assert_equal %i[deferrer_decree codex_decree after_decree deferred], h.app.log.grep(Symbol) - [:one_decree]
    end
  end
end
