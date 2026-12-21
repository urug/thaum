# frozen_string_literal: true

require "test_helper"

# Instance-side delivery of key_mapping / event_mapping, and `relay`.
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
      left: ->(_event) { @calls << :left_lambda },
      right: -> { @calls << [:right_lambda, @tag] },
      "x" => :relay_method,
      "y" => -> { relay },
      "z" => :boom,
      "w" => -> { raise "lambda boom" }
    )
    event_mapping PingEvent => :ping, Data => ->(e) { @calls << [:base, e.class] }

    attr_writer :tag

    private

    def c_up = relay
    def down_with_event(event) = @calls << [:down, event.key]
    def relay_method = relay
    def boom = raise("method boom")
    def ping = @calls << :ping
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

  def test_lambda_with_event_param
    s = Child.new
    s.thaum_deliver_key(key(:left))

    assert_equal [:left_lambda], s.calls
  end

  def test_lambda_with_zero_params_runs_on_instance
    s = Child.new
    s.tag = :mine
    s.thaum_deliver_key(key(:right))

    assert_equal [%i[right_lambda mine]], s.calls
  end

  def test_relay_from_method_reaches_on_key
    s = Child.new
    s.thaum_deliver_key(key("x"))

    assert_equal [[:on_key, "x"]], s.calls
  end

  def test_relay_from_lambda_reaches_on_key
    s = Child.new
    s.thaum_deliver_key(key("y"))

    assert_equal [[:on_key, "y"]], s.calls
  end

  def test_relay_does_not_try_parent_binding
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

  def test_relay_from_event_handler_reaches_on_event
    klass = Class.new(Parent) do
      event_mapping PingEvent => -> { relay }
    end
    s = klass.new
    s.thaum_deliver_event(PingEvent.new(n: 1))

    assert_equal [[:on_event, PingEvent]], s.calls
  end

  def test_relay_outside_handler_raises
    err = assert_raises(Thaum::Error) { Parent.new.relay }

    assert_equal "relay called outside a mapped handler", err.message
  end

  def test_relay_outside_handler_raises_in_on_key
    klass = Class.new(Parent) { def on_key(_event) = relay }
    assert_raises(Thaum::Error) { klass.new.thaum_deliver_key(key("q")) }
  end

  def test_raising_handler_still_logged_relay_not
    s = Child.new
    _out, err = capture_io do
      Thaum.safe_invoke("Child#key") { s.thaum_deliver_key(key("z")) }
      Thaum.safe_invoke("Child#key") { s.thaum_deliver_key(key("w")) }
    end

    assert_includes err, "method boom"
    assert_includes err, "lambda boom"

    _out, err = capture_io do
      Thaum.safe_invoke("Child#key") { s.thaum_deliver_key(key("x")) }
      Thaum.safe_invoke("Child#key") { s.thaum_deliver_key(key("y")) }
    end

    assert_equal "", err
  end
end
