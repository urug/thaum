# frozen_string_literal: true

require "test_helper"

# The App's "unhandled event" warning describes an event by the shape of its
# fields, never their text: it goes to the log file, and an event can carry
# whatever the user typed or copied.
class TestEventShape < Minitest::Test
  SECRET = "correct horse battery staple"

  def shape(event) = Thaum::Log.event_shape(event)

  def test_strings_show_class_and_length_not_text
    result = shape(Thaum::TextArea::SubmittedEvent.new(value: SECRET))

    assert_equal "Thaum::TextArea::SubmittedEvent (value: String[28])", result
  end

  def test_copied_text_is_not_shown
    result = shape(Thaum::TextArea::CopiedEvent.new(text: SECRET))

    assert_equal "Thaum::TextArea::CopiedEvent (text: String[28])", result
  end

  def test_unmasked_text_input_value_is_not_shown
    refute_includes shape(Thaum::TextInput::SubmittedEvent.new(value: SECRET)), SECRET
  end

  def test_masked_values_stay_masked_without_a_length
    result = shape(Thaum::TextInput::SubmittedEvent.new(value: SECRET, masked: true))

    assert_equal "Thaum::TextInput::SubmittedEvent (value: [masked])", result
  end

  def test_numbers_symbols_booleans_and_nil_are_shown
    assert_equal "Thaum::Select::SelectedEvent (index: 2, item: String[3])",
                 shape(Thaum::Select::SelectedEvent.new(index: 2, item: "Opt"))
    assert_equal "Thaum::Codex::TurnedEvent (from: :a, to: nil)",
                 shape(Thaum::Codex::TurnedEvent.new(from: :a, to: nil))
    assert_equal "Thaum::Checkbox::ChangedEvent (checked: true)",
                 shape(Thaum::Checkbox::ChangedEvent.new(checked: true))
  end

  def test_collections_show_their_size_not_their_contents
    result = shape(Thaum::Table::SelectedEvent.new(index: 0, row: [SECRET, "b"]))

    assert_equal "Thaum::Table::SelectedEvent (index: 0, row: Array[2])", result
  end

  def test_other_objects_show_only_their_class
    node = Thaum::TreeView::Node.new(label: SECRET, children: [], value: { id: 1 })
    result = shape(Thaum::TreeView::SelectedEvent.new(node:, path: [0, 1]))

    assert_equal "Thaum::TreeView::SelectedEvent (node: Thaum::TreeView::Node, path: Array[2])", result
  end

  def test_an_event_with_no_fields_is_just_its_class
    assert_equal "Thaum::Codex::TurnNext", shape(Thaum::Codex::TurnNext.new)
  end

  AppStruct = Struct.new(:note)

  def test_structs_and_plain_objects
    assert_equal "TestEventShape::AppStruct (note: String[28])", shape(AppStruct.new(SECRET))
    assert_equal "String", shape(SECRET)
  end

  def test_an_anonymous_event_class_is_still_named
    assert_match(/\A#<Class:0x\h+> \(value: 1\)\z/, shape(Data.define(:value).new(value: 1)))
    assert_match(/\A#<Class:0x\h+>\z/, shape(Data.define.new))
  end
end
