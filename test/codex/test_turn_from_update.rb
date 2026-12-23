# frozen_string_literal: true

require_relative "codex_fixtures"

# A Codex that turns from its own on_update: the turn is announced once the
# context has reached every node, and delivery is not cut short.
class TestCodexTurnFromUpdate < Minitest::Test
  include CodexFixtures

  # Turns to the page the context names.
  class UpdatedBook < CodexFixtures::Book
    attr_reader :log

    def initialize(log = [])
      super()
      @log = log
    end

    def on_update(context)
      @log << :codex_update
      turn_to(page: context[:page]) if context[:page]
    end

    def on_turned(from:, to:)
      @log << [:on_turned, from, to]
      super
    end
  end

  # Records the contexts it receives.
  class Listener < CodexFixtures::Label
    attr_reader :contexts

    def initialize(label, log)
      super(label)
      @log      = log
      @contexts = []
    end

    def on_update(context)
      @log << :"#{label}_update"
      @contexts << context
    end
  end

  # The Codex between two Listeners, so one is delivered after it.
  class ListenerApp < CodexFixtures::BookApp
    attr_reader :log, :after

    def initialize(codex)
      super
      @log   = codex.log
      @after = Listener.new("after", @log)
    end

    def partition
      vertical do
        region(height: 1)     { @chrome }
        region(height: :fill) { @codex }
        region(height: 1)     { @after }
      end
    end

    def on_event(event)
      @log << [:event, event.from, event.to] if event.is_a?(Thaum::Codex::TurnedEvent)
      super
    end
  end

  # A second turning Codex below the first, before the trailing Listener, so
  # the second's turn mounts a page while the delivery is still under way.
  class TwoBookApp < ListenerApp
    def initialize(codex)
      super
      @second = UpdatedBook.new(@log)
    end

    def partition
      vertical do
        region(height: 1) { @chrome }
        region(height: 3) { @codex }
        region(height: 3) { @second }
        region(height: 1) { @after }
      end
    end
  end

  # Queues a block with thaum_after_update from its on_update.
  class Deferrer < CodexFixtures::Label
    def initialize(log)
      super("deferrer")
      @log = log
    end

    def on_update(_context)
      @thaum_app.thaum_after_update(self) { @log << :deferred }
    end
  end

  # The Deferrer ahead of a turning Codex and a trailing Listener.
  class DeferrerApp < ListenerApp
    def partition
      vertical do
        region(height: 1)     { @deferrer ||= Deferrer.new(@log) }
        region(height: :fill) { @codex }
        region(height: 1)     { @after }
      end
    end
  end

  def turns_of(app) = app.turned_events.map { |e| [e.from, e.to] }

  def run_listener_app(codex = UpdatedBook.new, &)
    Thaum::Test::Harness.run(ListenerApp.new(codex), cols: 30, rows: 8, &)
  end

  def test_turn_from_on_update_shows_the_page_and_announces_it
    run_listener_app do |h|
      h.app.change_context(page: :two)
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
      h.app.change_context(page: :two)

      assert_equal [{ page: :two }], h.app.after.contexts
    end
  end

  def test_turn_is_announced_after_delivery_finishes
    run_listener_app do |h|
      h.app.change_context(page: :two)

      assert_equal [:codex_update, :after_update, %i[on_turned one two], %i[event one two]],
                   h.app.log.grep_v(:one_update)
    end
  end

  def test_an_overlay_still_gets_the_update
    run_listener_app do |h|
      listener = Listener.new("overlay", h.app.log)
      h.app.summon(TestSupport::PlacedOverlay.new(listener, width: 10, height: 3))
      h.app.change_context(page: :two)

      assert_equal [{ page: :two }], listener.contexts
    end
  end

  def test_a_later_turn_announces_only_itself
    run_listener_app do |h|
      h.app.change_context(page: :two)
      h.app.codex.turn_to(page: :three)

      assert_equal [%i[one two], %i[two three]], turns_of(h.app)
    end
  end

  def test_turn_from_the_update_handed_over_at_mount_is_announced
    app = ListenerApp.new(UpdatedBook.new)
    app.change_context(page: :two)
    Thaum::Test::Harness.run(app, cols: 30, rows: 8) do |h|
      h.tick

      assert_equal :two, app.codex.current_page_name
      assert_includes h.text, "page:two"
      assert_equal [%i[one two]], turns_of(app)
      assert_equal [:codex_update, :after_update, %i[on_turned one two], %i[event one two]],
                   app.log.grep_v(:one_update)
    end
  end

  def test_turns_of_two_codexes_are_announced_after_the_whole_delivery
    Thaum::Test::Harness.run(TwoBookApp.new(UpdatedBook.new), cols: 30, rows: 10) do |h|
      h.app.change_context(page: :two)

      assert_equal [:codex_update, :codex_update, :after_update,
                    %i[on_turned one two], %i[event one two], %i[on_turned one two], %i[event one two]],
                   h.app.log.grep_v(:one_update)
    end
  end

  # A page mounted mid-delivery gets the context through thaum_deliver_context;
  # that nested hand-over must not run what an earlier node queued.
  def test_after_update_waits_out_a_page_mounted_mid_delivery
    Thaum::Test::Harness.run(DeferrerApp.new(UpdatedBook.new), cols: 30, rows: 8) do |h|
      h.app.change_context(page: :two)

      assert_equal %i[codex_update after_update deferred], h.app.log.grep(Symbol) - [:one_update]
    end
  end
end
