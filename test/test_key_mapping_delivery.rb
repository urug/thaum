# frozen_string_literal: true

require "test_helper"

# Instance-side delivery of key_mapping / event_mapping, and a mapped
# handler falling through by calling on_key / on_event itself.
class TestKeyMappingDelivery < Minitest::Test
  PingEvent = Thaum::Event.define(:n)
  class LoudPingEvent < PingEvent
  end
  OtherEvent = Thaum::Event.define(:n)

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

  def test_first_matching_entry_wins_in_table_order
    s = Child.new
    s.thaum_deliver_event(OtherEvent.new(n: 1))

    assert_equal [[:base, OtherEvent]], s.calls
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
