# frozen_string_literal: true

require "test_helper"

# The focus_group declaration: which Octagrams are one Tab stop with arrow
# navigation inside. Panel is one unless opted out.
class TestFocusGroups < Minitest::Test
  class Box
    include Thaum::Sigil
  end

  class PlainGroup
    include Thaum::Octagram
  end

  class Toolbar
    include Thaum::Octagram

    focus_group
  end

  class SubToolbar < Toolbar; end

  class LooseToolbar < Toolbar
    focus_group false
  end

  class Dialog
    include Thaum::Overlay
  end

  def test_an_octagram_is_not_a_focus_group_by_default
    refute PlainGroup.new.focus_group?
    refute_predicate PlainGroup, :focus_group?
  end

  def test_an_octagram_class_opts_in_with_focus_group
    assert_predicate Toolbar.new, :focus_group?
    assert_predicate SubToolbar.new, :focus_group?
    refute_predicate LooseToolbar.new, :focus_group?
  end

  def test_panel_is_a_focus_group_unless_opted_out
    box = Box.new

    assert_predicate Thaum::Panel.new(child: box), :focus_group?
    refute_predicate Thaum::Panel.new(child: box, focus_group: false), :focus_group?
  end

  def test_panel_rejects_a_non_boolean_focus_group
    assert_raises(ArgumentError) { Thaum::Panel.new(child: Box.new, focus_group: nil) }
    assert_raises(ArgumentError) { Thaum::Panel.new(child: Box.new, focus_group: :yes) }
  end

  def test_focus_group_on_a_sigil_or_overlay_class_raises
    assert_raises(ArgumentError) { Class.new { include Thaum::Sigil }.focus_group }
    assert_raises(ArgumentError) { Class.new { include Thaum::Overlay }.focus_group }
    assert_raises(ArgumentError) { Class.new(Dialog).focus_group }
  end

  def test_a_sigil_class_is_never_a_focus_group
    refute_predicate Box, :focus_group?
  end
end
