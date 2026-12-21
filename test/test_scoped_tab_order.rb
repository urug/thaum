# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Scoped Tab (Tab while focus is inside an Octagram) follows focus_order,
# so Tab and focus_next agree, and survives a scope with nothing focusable.
class TestScopedTabOrder < Minitest::Test
  class Box
    include Thaum::Sigil

    attr_writer :focusable

    def initialize(label) = (@label = label)
    def focusable? = @focusable != false
    def inspect = "#<Box #{@label}>"
  end

  class Group
    include Thaum::Octagram

    def initialize(children) = (@children = children)

    def partition
      vertical { @children.each { |c| region(height: :fill) { c } } }
    end
  end

  class ReversedGroup < Group
    def focus_order = @children.reverse
  end

  class HostApp
    include Thaum::App

    def initialize(children, order: nil)
      @children = children
      @order = order
    end

    def focus_order = @order

    def partition
      vertical { @children.each { |c| region(height: :fill) { c } } }
    end
  end

  def rect = Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24)

  def mount(app)
    app.thaum_run_partition(rect:)
    app.thaum_wire_sigils
    app.thaum_validate_focus_order_tree
    app
  end

  def boxes(labels) = labels.map { |l| Box.new(l) }

  def press_tab(app, shift: false)
    app.focused_sigil.emit(Thaum::KeyEvent.new(key: :tab, shift:))
  end

  # Focus `start`, press (Shift-)Tab `times` times, return every Sigil focused.
  def tab_walk(app, start, times, shift: false)
    app.focus(start)
    [start] + Array.new(times) do
      press_tab(app, shift:)
      app.focused_sigil
    end
  end

  def focus_next_walk(app, start, times)
    app.focus(start)
    [start] + Array.new(times) do
      app.focus_next
      app.focused_sigil
    end
  end

  # ---- Bug A: focus_order inside an Octagram ----------------------------

  def test_tab_inside_an_octagram_follows_its_focus_order
    a, b, c = boxes(%i[a b c])
    app = mount(HostApp.new([ReversedGroup.new([a, b, c])]))

    assert_equal [c, b, a, c], tab_walk(app, c, 3)
    assert_equal focus_next_walk(app, c, 3), tab_walk(app, c, 3)
  end

  def test_shift_tab_inside_an_octagram_follows_its_focus_order
    a, b, c = boxes(%i[a b c])
    app = mount(HostApp.new([ReversedGroup.new([a, b, c])]))

    assert_equal [a, b, c, a], tab_walk(app, a, 3, shift: true)
  end

  def test_tab_into_an_octagram_enters_at_the_ends_of_its_focus_order
    x = Box.new(:x)
    a, b, c = boxes(%i[a b c])
    app = mount(HostApp.new([Group.new([x]), ReversedGroup.new([a, b, c])]))

    assert_equal [x, c], tab_walk(app, x, 1)
    assert_equal [x, a], tab_walk(app, x, 1, shift: true)
  end

  def test_tab_inside_an_octagram_follows_an_app_focus_order
    x = Box.new(:x)
    a, b = boxes(%i[a b])
    app = mount(HostApp.new([x, Group.new([a, b])], order: [b, a, x]))

    assert_equal [b, a, x, b], tab_walk(app, b, 3)
    assert_equal focus_next_walk(app, b, 3), tab_walk(app, b, 3)
  end

  # An App focus_order that interleaves a nested Octagram's leaves with a
  # sibling's can't be followed leaf by leaf, but Tab and Shift-Tab must
  # still reach every unit, each the reverse of the other.
  def test_interleaved_focus_order_still_reaches_every_unit_both_ways
    a, b, c = boxes(%i[a b c])
    outer = Group.new([Group.new([a, c]), b])
    app = mount(HostApp.new([outer], order: [a, b, c]))

    assert_equal [a, c, b, a], tab_walk(app, a, 3)
    assert_equal [a, b, c, a], tab_walk(app, a, 3, shift: true)
  end

  # With the App's focus_order listing a2 second and a1 last, the Octagram
  # holding both is one unit placed where its first listed Sigil is
  # (second), not its last (after c1).
  def test_an_interleaved_octagram_is_visited_where_its_first_listed_sigil_is
    a1, a2, b1, c1 = boxes(%i[a1 a2 b1 c1])
    app = mount(HostApp.new([Group.new([a1, a2]), b1, c1], order: [b1, a2, c1, a1]))

    assert_equal [b1, a2, a1, c1, b1], tab_walk(app, b1, 4)
  end

  # A Sigil outside any Octagram takes the same scoped path as one inside,
  # so Tab from it agrees with Tab from inside: with the App's focus_order
  # interleaving the Octagram's leaves (a1, b1, a2), Tab visits the
  # Octagram where a1 is listed, its Sigils together, and never strands a1.
  def test_tab_from_outside_an_octagram_agrees_with_tab_from_inside
    a1, a2, b1 = boxes(%i[a1 a2 b1])
    app = HostApp.new([Group.new([a1, a2]), b1], order: [a1, b1, a2])

    Thaum::Test::Harness.run(app) do |h|
      h.app.focus(a1)
      seen = [h.focused] + Array.new(6) { h.key(:tab).then { h.focused } }
      assert_equal [a1, a2, b1, a1, a2, b1, a1], seen

      seen = [h.focused] + Array.new(6) { h.key(:tab, shift: true).then { h.focused } }
      assert_equal [a1, b1, a2, a1, b1, a2, a1], seen
    end
  end

  # ---- Bug B: nothing focusable left in the scope -----------------------

  def test_tab_bubbles_out_of_an_octagram_with_nothing_focusable
    x, y, t = boxes(%i[x y t])
    app = mount(HostApp.new([x, Group.new([t]), y]))
    app.focus(t)
    t.focusable = false

    _, err = capture_io { press_tab(app) }
    assert_empty err
    assert_same x, app.focused_sigil, "Tab enters the App scope at its first unit"

    t.focusable = true
    app.focus(t)
    t.focusable = false
    _, err = capture_io { press_tab(app, shift: true) }
    assert_empty err
    assert_same y, app.focused_sigil, "Shift-Tab enters the App scope at its last unit"
  end

  def test_tab_with_nothing_focusable_anywhere_keeps_focus
    t = Box.new(:t)
    app = mount(HostApp.new([Group.new([t])]))
    app.focus(t)
    t.focusable = false

    _, err = capture_io { press_tab(app) }
    assert_empty err
    assert_same t, app.focused_sigil
  end

  def test_shift_tab_from_an_unlisted_sigil_enters_its_scope_at_the_last_unit
    a, t, b = boxes(%i[a t b])
    app = mount(HostApp.new([Group.new([a, t, b])]))
    app.focus(t)
    t.focusable = false

    press_tab(app, shift: true)
    assert_same b, app.focused_sigil

    t.focusable = true
    app.focus(t)
    t.focusable = false
    press_tab(app)
    assert_same a, app.focused_sigil
  end
end
