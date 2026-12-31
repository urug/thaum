# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# A mapped method the node lacks or can't call is an error at startup and
# under the Harness, and a logged warning for a node first mounted
# mid-session in a running app.
class TestKeyMappingMissingMethod < Minitest::Test
  Ping = Thaum::Event.define(:n)

  class Leaf
    include Thaum::Sigil

    def render(canvas:, theme:); end
  end

  class BadLeaf < Leaf
    key_mapping up: :nope
  end

  class SpaceBadLeaf < Leaf
    key_mapping " " => :nope
  end

  class EventBadLeaf < Leaf
    event_mapping Ping => :nope_event
  end

  # The parent's Ping entry names no method, but the child remaps Ping, so
  # the parent's entry can never run for the child and isn't checked there.
  class ShadowedParent < Leaf
    event_mapping Ping => :missing_in_parent
  end

  class ShadowingChild < ShadowedParent
    event_mapping Ping => :present

    def present; end
  end

  # A child's general entry doesn't cover the parent's more specific Ping
  # entry: Ping still goes to the parent's, so it is checked.
  class GeneralChild < ShadowedParent
    event_mapping Thaum::Event => :ignore_event
  end

  # Declared first, a general entry still loses to a specific one.
  class GeneralFirstLeaf < Leaf
    event_mapping Thaum::Event => :ignore_event, Ping => :missing_specific
  end

  # Kernel's private #open would answer respond_to?(:open, true).
  class KernelNameLeaf < Leaf
    key_mapping enter: :open
  end

  class PrivateOk < Leaf
    key_mapping up: :hidden

    private

    def hidden; end
  end

  # Each takes too many required arguments for delivery to call it.
  class TwoArgLeaf < Leaf
    key_mapping up: :two

    private

    def two(_event, _other); end
  end

  class RestTwoLeaf < Leaf
    event_mapping Ping => :needs_two

    def needs_two(_a, _b, *_rest); end
  end

  # A required keyword and two required positionals:
  # delivery can call none of them with no argument or with the event.
  class KeyreqLeaf < Leaf
    key_mapping up: :act

    def act(event:); end
  end

  class EventAndKeyreqLeaf < Leaf
    key_mapping up: :act

    def act(event, flag:); end
  end

  class TwoPositionalLeaf < Leaf
    key_mapping up: :act

    def act(a, b); end
  end

  # Every signature delivery can call: none, one, optional, splat, one plus
  # splat, one plus an optional keyword, an optional keyword alone, keywords
  # alone (**), a block.
  class CallableLeaf < Leaf
    key_mapping up: :none, down: :one, left: :optional, right: :splat, home: :one_and_rest,
                end: :one_and_option, page_up: :option_only, page_down: :with_block,
                insert: :keywords_only

    def none; end
    def one(_event); end
    def optional(_event = nil); end
    def splat(*); end
    def one_and_rest(_event, *_rest); end
    def one_and_option(_event, flag: 1); end
    def option_only(flag: 1); end
    def keywords_only(**); end
    def with_block(&); end
  end

  class Overlay
    include Thaum::Octagram

    key_mapping "x" => :absent

    def partition = vertical { region(height: 1) { Leaf.new } }
    def takes_keyboard? = false
  end

  class Host
    include Thaum::App

    attr_accessor :body

    def initialize(body = Leaf.new) = @body = body

    def partition
      content = body
      vertical { region(height: :fill) { content } }
    end
  end

  # Summons a bad overlay from inside a mapped key handler (run by dispatch
  # under safe_invoke).
  class SummonOnKeyApp < Host
    key_mapping "s" => :summon_bad

    private

    def summon_bad = summon(Overlay.new)
  end

  # Repartitions in a bad node from its own on_mount (run under safe_invoke),
  # after startup's check of the first body has passed.
  class RepartitionInMountApp < Host
    def on_mount
      self.body = BadLeaf.new
      repartition
    end
  end

  class BadApp < Host
    key_mapping "q" => :quit_now
  end

  def start(app) = Thaum::Test::Harness.run(app, &:itself)

  def start_loop(app)
    Thaum::Runtime::Loop.new(
      app:, queue: Thread::Queue.new, terminal: Thaum::Test::FakeTerminal.new(cols: 80, rows: 24),
      renderer: Thaum::Test::CapturingRenderer.new, cols: 80, rows: 24
    ).start
  end

  def with_strict(value)
    previous = Thaum.strict_mappings?
    Thaum.thaum_strict_mappings = value
    yield
  ensure
    Thaum.thaum_strict_mappings = previous
  end

  def test_sigil_missing_method_raises_at_startup
    error = assert_raises(Thaum::MissingMappedMethodError) { start(Host.new(BadLeaf.new)) }
    assert_includes error.message, "BadLeaf"
    assert_includes error.message, "up"
    assert_includes error.message, ":nope"
  end

  def test_a_missing_method_names_the_key_quoted_so_space_shows
    error = assert_raises(Thaum::MissingMappedMethodError) { start(Host.new(SpaceBadLeaf.new)) }
    assert_includes error.message, 'SpaceBadLeaf maps " " to :nope'
    error = assert_raises(Thaum::MissingMappedMethodError) { start(Host.new(BadLeaf.new)) }
    assert_includes error.message, "BadLeaf maps :up to :nope"
  end

  def test_event_mapping_missing_method_names_event_class
    error = assert_raises(Thaum::MissingMappedMethodError) { start(Host.new(EventBadLeaf.new)) }
    assert_includes error.message, "Ping"
    assert_includes error.message, "nope_event"
  end

  def test_app_itself_is_checked
    error = assert_raises(Thaum::MissingMappedMethodError) { start(BadApp.new) }
    assert_includes error.message, "BadApp"
    assert_includes error.message, "q"
  end

  def test_a_mapped_method_needing_two_arguments_raises_at_startup
    error = assert_raises(Thaum::MissingMappedMethodError) { start(Host.new(TwoArgLeaf.new)) }
    assert_includes error.message, "TwoArgLeaf"
    assert_includes error.message, "up"
    assert_includes error.message, ":two"
    assert_includes error.message, "it needs two or more positional arguments"
    assert_includes error.message, "a mapped method must be callable with no arguments or with just the event"
  end

  def test_an_event_mapped_method_needing_two_arguments_raises_at_startup
    error = assert_raises(Thaum::MissingMappedMethodError) { start(Host.new(RestTwoLeaf.new)) }
    assert_includes error.message, "Ping"
    assert_includes error.message, ":needs_two"
  end

  def test_a_required_keyword_raises_at_startup
    error = assert_raises(Thaum::MissingMappedMethodError) { start(Host.new(KeyreqLeaf.new)) }
    assert_includes error.message, "KeyreqLeaf maps :up to :act"
    assert_includes error.message, "#act(event:)"
    assert_includes error.message, "it needs a required keyword (event:)"
    assert_includes error.message, "a mapped method must be callable with no arguments or with just the event"
  end

  def test_two_required_positionals_raise_at_startup
    error = assert_raises(Thaum::MissingMappedMethodError) { start(Host.new(TwoPositionalLeaf.new)) }
    assert_includes error.message, "#act(a, b)"
    assert_includes error.message, "it needs two or more positional arguments"
    assert_includes error.message, "a mapped method must be callable with no arguments or with just the event"
  end

  def test_a_required_keyword_beside_the_event_names_the_keyword
    error = assert_raises(Thaum::MissingMappedMethodError) { start(Host.new(EventAndKeyreqLeaf.new)) }
    assert_includes error.message, "#act(event, flag:)"
    assert_includes error.message, "it needs a required keyword (flag:)"
    refute_includes error.message, "two or more"
  end

  def test_a_parent_event_entry_its_subclass_remaps_is_not_checked
    Thaum::Test::Harness.run(Host.new(ShadowingChild.new)) { |h| assert h.running? }
    error = assert_raises(Thaum::MissingMappedMethodError) { start(Host.new(ShadowedParent.new)) }
    assert_includes error.message, ":missing_in_parent"
  end

  def test_methods_delivery_can_call_pass
    Thaum::Test::Harness.run(Host.new(CallableLeaf.new)) { |h| assert h.running? }
  end

  def test_a_two_argument_method_mounted_mid_session_logs_when_switch_off
    Thaum::Test::Harness.run(Host.new) do |h|
      with_strict(false) do
        _, err = capture_io do
          h.app.body = TwoArgLeaf.new
          h.app.repartition
        end
        assert_equal 1, err.lines.size
        assert_includes err, "TwoArgLeaf"
        assert h.running?
      end
    end
  end

  def test_a_parent_entry_more_specific_than_a_childs_general_entry_is_checked
    error = assert_raises(Thaum::MissingMappedMethodError) { start(Host.new(GeneralChild.new)) }
    assert_includes error.message, "GeneralChild maps #{Ping} to :missing_in_parent"
  end

  def test_a_specific_entry_declared_after_a_general_one_is_checked
    error = assert_raises(Thaum::MissingMappedMethodError) { start(Host.new(GeneralFirstLeaf.new)) }
    assert_includes error.message, "GeneralFirstLeaf maps #{Ping} to :missing_specific"
  end

  def test_a_name_only_kernel_defines_counts_as_missing
    error = assert_raises(Thaum::MissingMappedMethodError) { start(Host.new(KernelNameLeaf.new)) }
    assert_includes error.message, "defines no #open method"
  end

  def test_private_method_satisfies_the_mapping
    Thaum::Test::Harness.run(Host.new(PrivateOk.new)) { |h| assert h.running? }
  end

  def test_startup_raises_even_with_the_switch_off
    # A Runtime::Loop built directly, so the Harness does not turn the switch on.
    with_strict(false) do
      assert_raises(Thaum::MissingMappedMethodError) { start_loop(Host.new(BadLeaf.new)) }
    end
  end

  def test_overlay_summoned_later_raises_under_harness
    Thaum::Test::Harness.run(Host.new) do |h|
      assert_raises(Thaum::MissingMappedMethodError) { h.app.summon(Overlay.new) }
    end
  end

  def test_repartitioned_in_node_raises_under_harness
    Thaum::Test::Harness.run(Host.new) do |h|
      h.app.body = BadLeaf.new
      assert_raises(Thaum::MissingMappedMethodError) { h.app.repartition }
    end
  end

  def test_harness_restores_the_switch_on_close
    refute Thaum.strict_mappings?
    Thaum::Test::Harness.run(Host.new) { |_| assert Thaum.strict_mappings? }
    refute Thaum.strict_mappings?
  end

  def test_mid_session_mount_logs_and_keeps_running_when_switch_off
    Thaum::Test::Harness.run(Host.new) do |h|
      with_strict(false) do
        _, err = capture_io do
          h.app.body = BadLeaf.new
          h.app.repartition
        end
        assert_equal 1, err.lines.size
        assert_includes err, "[Thaum]"
        assert_includes err, "BadLeaf"
        assert h.running?
        capture_io { h.key(:up) } # still fails when pressed; dispatch logs it
        assert h.running?
      end
    end
  end

  def test_overlay_summoned_mid_session_logs_when_switch_off
    Thaum::Test::Harness.run(Host.new) do |h|
      with_strict(false) do
        _, err = capture_io { h.app.summon(Overlay.new) }
        assert_equal 1, err.lines.size
        assert_includes err, "Overlay"
        assert_includes err, "absent"
      end
    end
  end

  def test_raise_escapes_safe_invoke_from_a_key_handler
    Thaum::Test::Harness.run(SummonOnKeyApp.new) do |h|
      assert_raises(Thaum::MissingMappedMethodError) { h.key("s") }
    end
  end

  def test_raise_escapes_safe_invoke_from_on_mount
    assert_raises(Thaum::MissingMappedMethodError) { start(RepartitionInMountApp.new) }
  end
end
