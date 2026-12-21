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

  # ---- ADR 0002: an Octagram's Sigils are one run in every focus_order --

  # An App focus_order that interleaves a nested Octagram's Sigils with a
  # sibling's names a sequence Tab, which moves one Octagram at a time,
  # can't follow, so it is rejected, at any depth: here the outer Group's
  # run is unbroken but the inner one's (a, c) is split by b.
  def test_a_focus_order_that_splits_a_nested_octagrams_sigils_raises
    a, b, c = boxes(%i[a b c])
    outer = Group.new([Group.new([a, c]), b])

    err = assert_raises(Thaum::FocusOrderError) { mount(HostApp.new([outer], order: [a, b, c])) }
    assert_match(/Group/, err.message)
  end

  # The example from ADR 0002: Panel holding a1, a2; sibling b1.
  def test_an_app_focus_order_that_interleaves_an_octagram_with_a_sibling_raises
    a1, a2, b1 = boxes(%i[a1 a2 b1])
    app = HostApp.new([Group.new([a1, a2]), b1], order: [a1, b1, a2])

    assert_raises(Thaum::FocusOrderError) { mount(app) }
    assert_raises(Thaum::FocusOrderError) { Thaum::Test::Harness.run(app) { nil } }
  end

  def test_an_octagram_focus_order_that_interleaves_a_nested_octagram_raises
    a1, a2, b1 = boxes(%i[a1 a2 b1])
    outer = Class.new(Group) { define_method(:focus_order) { [a1, b1, a2] } }.new([Group.new([a1, a2]), b1])

    assert_raises(Thaum::FocusOrderError) { mount(HostApp.new([outer])) }
  end

  # A repartition that splits an Octagram's run raises, as one that
  # leaves a focus_order with an unknown entry does.
  def test_a_repartition_that_splits_an_octagrams_sigils_raises
    a1, a2, b1 = boxes(%i[a1 a2 b1])
    group = Group.new([a1])
    app = HostApp.new([group, b1], order: [a1, b1])

    Thaum::Test::Harness.run(app) do
      group.instance_variable_set(:@children, [a1, a2])
      app.instance_variable_set(:@order, [a1, b1, a2])

      assert_raises(Thaum::FocusOrderError) { app.repartition }
    end
  end

  # A run may sit anywhere, in any internal order: with the App's
  # focus_order listing the Octagram's Sigils second and third, reversed,
  # Tab visits them there and in that order, as focus_next does.
  def test_an_octagram_run_placed_after_a_sibling_is_followed_by_tab_and_focus_next
    a1, a2, b1, c1 = boxes(%i[a1 a2 b1 c1])
    app = mount(HostApp.new([Group.new([a1, a2]), b1, c1], order: [b1, a2, a1, c1]))

    assert_equal [b1, a2, a1, c1, b1], tab_walk(app, b1, 4)
    assert_equal focus_next_walk(app, b1, 4), tab_walk(app, b1, 4)
    assert_equal [b1, c1, a1, a2, b1], tab_walk(app, b1, 4, shift: true)
  end

  # A Sigil outside any Octagram takes the same scoped path as one inside,
  # so Tab from it agrees with Tab from inside, and both agree with
  # focus_next.
  def test_tab_from_outside_an_octagram_agrees_with_tab_from_inside
    a1, a2, b1 = boxes(%i[a1 a2 b1])
    app = HostApp.new([Group.new([a1, a2]), b1], order: [b1, a2, a1])

    Thaum::Test::Harness.run(app) do |h|
      h.app.focus(b1)
      seen = [h.focused] + Array.new(6) { h.key(:tab).then { h.focused } }
      assert_equal [b1, a2, a1, b1, a2, a1, b1], seen

      h.app.focus(a2)
      seen = [h.focused] + Array.new(6) { h.key(:tab).then { h.focused } }
      assert_equal [a2, a1, b1, a2, a1, b1, a2], seen

      seen = [h.focused] + Array.new(6) { h.key(:tab, shift: true).then { h.focused } }
      assert_equal [a2, b1, a1, a2, b1, a1, a2], seen
    end
  end

  # ---- Re-entry: an Octagram keeps no focus of its own ------------------

  # Tab entering an Octagram lands on its edge (Shift-Tab, its last unit),
  # not on the Sigil focused there on an earlier visit.
  def test_tab_reentering_an_octagram_lands_on_its_edge_not_the_sigil_last_focused_there
    street, city, zip, save = boxes(%i[street city zip save])
    app = mount(HostApp.new([Group.new([street, city, zip]), save]))

    app.focus(city)
    app.focus(save)
    press_tab(app, shift: true)
    assert_same zip, app.focused_sigil

    app.focus(city)
    app.focus(save)
    press_tab(app)
    assert_same street, app.focused_sigil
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
