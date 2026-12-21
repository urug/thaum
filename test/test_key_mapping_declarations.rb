# frozen_string_literal: true

require "test_helper"

# Class-level key_mapping / event_mapping declarations: recording, validation
# and inheritance. Delivery is tested elsewhere.
class TestKeyMappingDeclarations < Minitest::Test
  SavedEvent = Thaum::Event.define(:path)
  LoadedEvent = Thaum::Event.define(:path)
  class CustomKeyEvent < Thaum::KeyEvent
  end

  def chord(spec) = Thaum::Chord.parse(spec)

  def sigil = Class.new { include Thaum::Sigil }

  def test_array_keys_share_action
    klass = sigil
    klass.key_mapping %i[delete backspace] => :rm
    assert_equal({ chord(:delete) => :rm, chord(:backspace) => :rm }, klass.key_mapping)
  end

  def test_symbol_values
    klass = sigil
    klass.key_mapping up: :up, down: :down
    assert_equal :down, klass.key_mapping[chord(:down)]
  end

  def test_rejects_string_value
    err = assert_raises(Thaum::KeyMappingError) { sigil.key_mapping up: "x" }
    assert_includes err.message, "name a method"
  end

  def test_rejects_a_lambda_with_a_hint_to_name_a_method
    err = assert_raises(Thaum::KeyMappingError) { sigil.key_mapping up: -> { :x } }
    assert_includes err.message, "a Symbol naming an instance method"
    assert_includes err.message, "name a method: up: :increment"
  end

  def test_rejects_a_block_proc
    assert_raises(Thaum::KeyMappingError) { sigil.key_mapping up: proc { |event| event } }
  end

  def test_event_mapping_rejects_a_lambda
    err = assert_raises(Thaum::KeyMappingError) { sigil.event_mapping Data => ->(event) { event } }
    assert_includes err.message, "name a method"
  end

  def test_rejects_non_hash
    assert_raises(Thaum::KeyMappingError) { sigil.key_mapping :up }
  end

  def test_nil_and_empty_specs_raise
    err = assert_raises(Thaum::KeyMappingError) { sigil.key_mapping nil => :x }
    assert_includes err.message, "nil names no key"
    err = assert_raises(Thaum::KeyMappingError) { sigil.key_mapping [] => :x }
    assert_includes err.message, "[] names no key"
    err = assert_raises(Thaum::KeyMappingError) { sigil.key_mapping "" => :x }
    assert_includes err.message, "\"\" names no key"
    err = assert_raises(Thaum::KeyMappingError) { sigil.key_mapping "": :x }
    assert_includes err.message, ":\"\" names no key"
    err = assert_raises(Thaum::KeyMappingError) { sigil.key_mapping [:up, nil] => :x }
    assert_includes err.message, "nil names no key"
  end

  def test_event_mapping_rejects_events_dispatch_never_routes_to_it
    {
      Thaum::KeyEvent => "map keys with key_mapping",
      CustomKeyEvent => "map keys with key_mapping",
      Thaum::MouseEvent => "handle it in on_mouse",
      Thaum::PasteEvent => "handle it in on_paste",
      Thaum::TickEvent => "handle it in on_tick",
      Thaum::ResizeEvent => "handle it in on_resize"
    }.each do |klass, hint|
      err = assert_raises(Thaum::KeyMappingError, klass.name) { sigil.event_mapping klass => :x }
      assert_includes err.message, "#{klass} never reaches event_mapping", klass.name
      assert_includes err.message, hint, klass.name
    end
  end

  def test_invalid_spec_raises
    assert_raises(Thaum::KeyMappingError) { sigil.key_mapping 3 => :a }
  end

  def test_no_argument_returns_frozen_table
    klass = sigil
    assert_predicate klass.key_mapping, :frozen?
    assert_empty klass.key_mapping
    assert_predicate klass.event_mapping, :frozen?
    assert_empty klass.event_mapping
  end

  def test_duplicate_across_calls_raises
    klass = sigil
    klass.key_mapping up: :a
    assert_raises(Thaum::KeyMappingError) { klass.key_mapping up: :b }
    assert_equal :a, klass.key_mapping[chord(:up)]
  end

  def test_duplicate_across_spellings_raises
    assert_raises(Thaum::KeyMappingError) { sigil.key_mapping "ctrl+s" => :a, "ctrl+S" => :b }
  end

  def test_a_duplicate_names_the_key_quoted_so_space_shows
    klass = sigil
    klass.key_mapping " " => :a
    err = assert_raises(Thaum::KeyMappingError) { klass.key_mapping " " => :b }
    assert_includes err.message, '" " is already mapped'
    err = assert_raises(Thaum::KeyMappingError) { sigil.key_mapping "ctrl+s" => :a, "ctrl+S" => :b }
    assert_includes err.message, '"ctrl+s" is already mapped'
  end

  def test_duplicate_across_array_and_single_raises
    assert_raises(Thaum::KeyMappingError) { sigil.key_mapping %i[up down] => :a, up: :b }
  end

  def test_failed_call_records_nothing
    klass = sigil
    assert_raises(Thaum::KeyMappingError) { klass.key_mapping up: :a, down: "bad" }
    assert_empty klass.key_mapping
  end

  def test_subclass_overrides_parent_chord_without_error
    parent = sigil
    parent.key_mapping up: :parent_up, down: :parent_down
    child = Class.new(parent)
    child.key_mapping up: :child_up
    assert_equal :child_up, child.key_mapping[chord(:up)]
    assert_equal :parent_down, child.key_mapping[chord(:down)]
    assert_equal :parent_up, parent.key_mapping[chord(:up)]
  end

  def test_parent_declared_after_subclass_is_seen
    parent = sigil
    child = Class.new(parent)
    parent.key_mapping up: :late
    assert_equal :late, child.key_mapping[chord(:up)]
  end

  def test_event_mapping_order
    parent = sigil
    parent.event_mapping SavedEvent => :parent_saved
    child = Class.new(parent)
    child.event_mapping LoadedEvent => :child_loaded
    assert_equal [[LoadedEvent, :child_loaded], [SavedEvent, :parent_saved]], child.event_mapping
  end

  def test_event_mapping_accepts_module_key
    klass = sigil
    klass.event_mapping Thaum::Event => :a
    assert_equal [[Thaum::Event, :a]], klass.event_mapping
  end

  def test_event_mapping_rejects_non_class_key
    assert_raises(Thaum::KeyMappingError) { sigil.event_mapping "SavedEvent" => :a }
  end

  def test_event_mapping_rejects_bad_action
    assert_raises(Thaum::KeyMappingError) { sigil.event_mapping SavedEvent => "x" }
  end

  def test_event_mapping_duplicate_class_raises
    klass = sigil
    klass.event_mapping SavedEvent => :a
    assert_raises(Thaum::KeyMappingError) { klass.event_mapping SavedEvent => :b }
  end

  def test_available_on_sigil_octagram_app_and_thaum_app_block
    [Thaum::Sigil, Thaum::Octagram, Thaum::App].each do |mixin|
      klass = Class.new { include mixin }
      klass.key_mapping "q" => :quit
      assert_equal :quit, klass.key_mapping[chord("q")], mixin.name
    end
  end

  def test_available_through_overlay_and_codex
    [Thaum::Overlay, Thaum::Codex].each do |mixin|
      klass = Class.new { include mixin }
      klass.key_mapping "q" => :quit
      assert_equal :quit, klass.key_mapping[chord("q")], mixin.name
    end
  end

  def test_thaum_app_block_can_declare_key_mapping
    captured = nil
    original = Thaum.method(:run)
    Thaum.define_singleton_method(:run) { |app, **| captured = app }
    begin
      Thaum.app { key_mapping "q" => :quit }
    ensure
      Thaum.define_singleton_method(:run, original)
    end
    assert_equal :quit, captured.class.key_mapping[chord("q")]
  end
end
