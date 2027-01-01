# frozen_string_literal: true

require "test_helper"

# Every public method a mixin defines lands in each user class that
# includes it, so a user method of the same name replaces it without a word
# (see test_internal_method_collisions.rb). Plain names are kept for the
# public API: methods users call, and hooks they override. Anything else a
# mixin makes public must start with thaum_.
#
# A new method failing here: if users are meant to call or override it, add
# it to PUBLIC (and document it); otherwise prefix it with thaum_ or make it
# private. The check is exact, so dropping or renaming a public method fails
# too: that is an API change, and belongs under Upgrading in the CHANGELOG.
class TestInternalMethodNames < Minitest::Test
  PUBLIC = {
    Thaum::App => %i[
      copy_to_clipboard on_event on_key on_mount on_mouse on_paste on_resize on_tick on_unmount
      quit quit? repartition request_redraw theme
    ],
    Thaum::Concerns::Scheduling => %i[after every scheduler],
    Thaum::Concerns::Delivery => %i[ignore_event],
    Thaum::Concerns::Summoner => %i[summon],
    Thaum::Concerns::LayerMember => %i[in_keyboard_layer?],
    Thaum::Concerns::TabNavigation => [],
    Thaum::Concerns::OverlayStack => %i[summon],
    Thaum::Concerns::Decree => [],
    Thaum::Concerns::FocusHandoff => %i[focus focus_next focus_prev focused_sigil move_focus],
    Thaum::Concerns::LayerRoot => %i[initial_focus],
    Thaum::Concerns::FocusContainers => [],
    Thaum::Concerns::WaitingChanges => [],
    Thaum::Layout => %i[partition rect repartition],
    Thaum::Concerns::FocusTree => %i[focus_order],
    Thaum::Concerns::KeyedMembers => [],
    Thaum::Concerns::RepartitionGuard => [],
    Thaum::Concerns::TreeIndex => [],
    Thaum::Octagram => %i[
      emit focus_group? initial_focus move_focus on_event on_focus_enter on_focus_leave on_key on_mount on_mouse
      on_paste on_tick on_unmount on_decree partition_inset render
    ],
    Thaum::Sigil => %i[
      emit focusable? focused? mouse_captured? on_blur on_event on_focus on_key on_mount on_mouse
      on_mouse_leave on_paste on_tick on_unmount on_decree rect rect= render request_redraw reset_pointer_state
    ],
    Thaum::Overlay => %i[dismiss on_key on_mouse on_paste takes_keyboard?],
    Thaum::Codex => %i[
      back current_page current_page_name first_page? history last_page? on_turned partition
      turn_first turn_last turn_next turn_prev turn_to
    ]
  }.freeze

  PUBLIC.each do |mod, allowed|
    define_method(:"test_#{mod.name.gsub('::', '_').downcase}_public_methods_are_api_or_thaum_prefixed") do
      unprefixed = mod.public_instance_methods(false).reject { |m| m.start_with?("thaum_") }

      assert_equal allowed.sort, unprefixed.sort,
                   "#{mod} has public methods that are neither listed public API nor thaum_-prefixed"
    end
  end

  # A mixin missing from PUBLIC would go unchecked.
  def test_every_mixin_users_include_is_checked
    included = [Thaum::App, Thaum::Layout, Thaum::Octagram, Thaum::Overlay, Thaum::Sigil, Thaum::Codex].flat_map(&:ancestors)
    thaum_mixins = included.uniq.select { |m| m.instance_of?(Module) && m.name&.start_with?("Thaum::") }

    assert_equal PUBLIC.keys.map(&:name).sort, thaum_mixins.map(&:name).sort
  end
end
