# frozen_string_literal: true

require "test_helper"

# Instance-side delivery of key_mapping / event_mapping, and a mapped
# handler falling through by calling on_key / on_event itself.
class TestKeyMappingDelivery < Minitest::Test
  PingEvent = Thaum::Event.define(:n)
  class LoudPingEvent < PingEvent
  end
  OtherEvent = Thaum::Event.define(:n)

  module Tagged; end

  class TaggedPingEvent < PingEvent
    include Tagged
  end

  module Extended; end

  ExtendedPingEvent = Thaum::Event.define(:n) do
    # Events are frozen once built, so extend before Data's initialize.
    def initialize(**)
      extend(Extended)

      super
    end
  end

  # Members that override #class and #singleton_class.
  MemberNamedEvent = Thaum::Event.define(:class, :singleton_class) do
    def initialize(**)
      extend(Extended)

      super
    end
  end

  class Parent
    include Thaum::Sigil

    attr_reader :calls

    key_mapping up: :p_up

    def initialize = (@calls = [])
    def on_key(event) = @calls << [:on_key, event.key]
    def on_event(event) = @calls << [:on_event, event.class]

    private

    def p_up = @calls << :p_up
  end

  class Child < Parent
    key_mapping(
      up: :c_up,
      down: :down_with_event,
      "x" => :fall_through,
      "z" => :boom
    )
    event_mapping PingEvent => :ping, Data => :base

    private

    def c_up(event) = on_key(event)
    def down_with_event(event) = @calls << [:down, event.key]
    def fall_through(event) = on_key(event)
    def boom = raise("method boom")
    def ping = @calls << :ping
    def base(event) = @calls << [:base, event.class]
  end

  def key(key, **mods) = Thaum::KeyEvent.new(key:, **mods)

  def test_exact_match_fires_and_modifier_misses
    s = Child.new
    s.thaum_deliver_key(key(:down))
    s.thaum_deliver_key(key(:down, ctrl: true))

    assert_equal [%i[down down], %i[on_key down]], s.calls
  end

  def test_symbol_with_zero_params
    s = Parent.new
    s.thaum_deliver_key(key(:up))

    assert_equal [:p_up], s.calls
  end

  def test_symbol_with_event_param
    s = Child.new
    s.thaum_deliver_key(key(:down))

    assert_equal [%i[down down]], s.calls
  end

  def test_an_optional_keyword_only_method_is_called_with_no_argument
    klass = Class.new(Parent) do
      key_mapping "k" => :keyword

      def keyword(flag: :default) = @calls << [:keyword, flag]
    end
    s = klass.new
    s.thaum_deliver_key(key("k"))

    assert_equal [%i[keyword default]], s.calls
  end

  def test_a_keywords_only_method_is_called_with_no_argument
    klass = Class.new(Parent) do
      key_mapping "k" => :keyword

      def keyword(**kw) = @calls << [:keyword, kw]
    end
    s = klass.new
    s.thaum_deliver_key(key("k"))

    assert_equal [[:keyword, {}]], s.calls
  end

  def test_a_class_defining_its_own_send_and_method_still_gets_its_mapped_methods
    klass = Class.new(Parent) do
      key_mapping enter: :send, "m" => :method

      def send(event) = @calls << [:send, event.key]
      def method(_event) = @calls << :method
    end
    s = klass.new
    s.thaum_deliver_key(key(:enter))
    s.thaum_deliver_key(key("m"))

    assert_equal [%i[send enter], :method], s.calls
  end

  def test_a_method_with_the_event_and_an_optional_keyword_gets_the_event
    klass = Class.new(Parent) do
      key_mapping "k" => :keyword

      def keyword(event, flag: :default) = @calls << [event.key, flag]
    end
    s = klass.new
    s.thaum_deliver_key(key("k"))

    assert_equal [["k", :default]], s.calls
  end

  def test_a_handler_calling_on_key_falls_through
    s = Child.new
    s.thaum_deliver_key(key("x"))

    assert_equal [[:on_key, "x"]], s.calls
  end

  def test_falling_through_does_not_try_the_parent_binding
    s = Child.new
    s.thaum_deliver_key(key(:up))

    assert_equal [%i[on_key up]], s.calls
  end

  def test_event_subclass_matches_mapped_class
    s = Child.new
    s.thaum_deliver_event(LoudPingEvent.new(n: 1))

    assert_equal [:ping], s.calls
  end

  def test_a_general_entry_takes_what_no_specific_entry_maps
    s = Child.new
    s.thaum_deliver_event(OtherEvent.new(n: 1))

    assert_equal [[:base, OtherEvent]], s.calls
  end

  def test_a_specific_entry_beats_a_general_one_declared_before_it
    klass = Class.new(Parent) do
      event_mapping Thaum::Event => :general, PingEvent => :specific

      def general = @calls << :general
      def specific = @calls << :specific
    end
    s = klass.new
    s.thaum_deliver_event(PingEvent.new(n: 1))
    s.thaum_deliver_event(OtherEvent.new(n: 1))

    assert_equal %i[specific general], s.calls
  end

  def test_a_parents_specific_entry_beats_a_subclasss_general_one
    parent = Class.new(Parent) do
      event_mapping PingEvent => :specific

      def specific = @calls << :specific
    end
    child = Class.new(parent) do
      event_mapping Thaum::Event => :general

      def general = @calls << :general
    end
    s = child.new
    s.thaum_deliver_event(LoudPingEvent.new(n: 1))
    s.thaum_deliver_event(OtherEvent.new(n: 1))

    assert_equal %i[specific general], s.calls
  end

  def test_a_subclasss_entry_beats_its_parents_for_the_same_key
    parent = Class.new(Parent) do
      event_mapping PingEvent => :from_parent

      def from_parent = @calls << :from_parent
    end
    child = Class.new(parent) do
      event_mapping PingEvent => :from_child

      def from_child = @calls << :from_child
    end
    s = child.new
    s.thaum_deliver_event(PingEvent.new(n: 1))

    assert_equal [:from_child], s.calls
  end

  # TaggedPingEvent's ancestors put Tagged before PingEvent.
  def test_an_included_module_ranks_by_its_place_in_the_ancestors
    klass = Class.new(Parent) do
      event_mapping PingEvent => :ping, Tagged => :tagged, Thaum::Event => :general

      def ping = @calls << :ping
      def tagged = @calls << :tagged
      def general = @calls << :general
    end
    s = klass.new
    s.thaum_deliver_event(TaggedPingEvent.new(n: 1))
    s.thaum_deliver_event(LoudPingEvent.new(n: 1))

    assert_equal %i[tagged ping], s.calls
  end

  # An extended module answers is_a? but isn't in event.class.ancestors: it
  # still matches, and as the most specific key.
  def test_a_module_extended_onto_the_event_matches_and_is_most_specific
    klass = Class.new(Parent) do
      event_mapping Thaum::Event => :general, Extended => :extended

      def general = @calls << :general
      def extended = @calls << :extended
    end
    s = klass.new
    s.thaum_deliver_event(ExtendedPingEvent.new(n: 1))

    assert_equal [:extended], s.calls
  end

  # An event whose is_a? claims a key in neither ancestor chain still
  # matches it, ranked after every key the chain does hold.
  def test_a_key_is_a_claims_outside_the_ancestors_ranks_last
    impostor = Class.new(OtherEvent) do
      def is_a?(klass) = klass == Tagged || super
    end
    klass = Class.new(Parent) do
      event_mapping Tagged => :claimed, Thaum::Event => :general

      def claimed = @calls << :claimed
      def general = @calls << :general
    end
    s = klass.new
    s.thaum_deliver_event(impostor.new(n: 1))

    assert_equal [:general], s.calls
  end

  # Data members named class and singleton_class override those methods:
  # delivery's ranking mustn't call them.
  def test_members_named_class_and_singleton_class_dont_break_ranking
    klass = Class.new(Parent) do
      event_mapping Thaum::Event => :general, Extended => :extended

      def general = @calls << :general
      def extended = @calls << :extended
    end
    unmapped = Class.new(Parent) { def on_event(_event) = @calls << :on_event }
    event = MemberNamedEvent.new(class: "notice", singleton_class: "x")
    s = klass.new
    s.thaum_deliver_event(event)
    u = unmapped.new
    u.thaum_deliver_event(event)

    assert_equal [:extended], s.calls
    assert_equal [:on_event], u.calls
  end

  def test_unmapped_event_reaches_on_event
    s = Parent.new
    s.thaum_deliver_event(PingEvent.new(n: 1))

    assert_equal [[:on_event, PingEvent]], s.calls
  end

  def test_an_event_handler_calling_on_event_falls_through
    klass = Class.new(Parent) do
      event_mapping PingEvent => :fall_back

      def fall_back(event) = on_event(event)
    end
    s = klass.new
    s.thaum_deliver_event(PingEvent.new(n: 1))

    assert_equal [[:on_event, PingEvent]], s.calls
  end

  def test_raising_handler_is_logged
    s = Child.new
    _out, err = capture_io do
      Thaum.safe_invoke("Child#key") { s.thaum_deliver_key(key("z")) }
    end

    assert_includes err, "method boom"
  end

  def test_module_key_matches_via_is_a
    klass = Class.new(Parent) do
      event_mapping Thaum::Event => :module_hit

      def module_hit = @calls << :module_hit
    end
    s = klass.new
    s.thaum_deliver_event(OtherEvent.new(n: 1))

    assert_equal [:module_hit], s.calls
  end

  def test_ignore_event_acknowledges_an_event_without_reaching_on_event
    klass = Class.new(Parent) { event_mapping PingEvent => :ignore_event }
    s = klass.new
    s.thaum_deliver_event(PingEvent.new(n: 1))

    assert_empty s.calls
  end

  def test_ignore_event_is_public_on_sigil_octagram_and_app
    [Thaum::Sigil, Thaum::Octagram, Thaum::App].each do |mixin|
      instance = Class.new { include mixin }.allocate
      assert_nil instance.ignore_event, mixin.name
      assert_nil instance.ignore_event(PingEvent.new(n: 1)), mixin.name
    end
  end

  def test_a_missing_mapped_method_raises_name_error_when_delivered_unchecked
    klass = Class.new(Parent) { key_mapping "m" => :no_such_method }
    assert_raises(NameError) { klass.new.thaum_deliver_key(key("m")) }
  end
end
