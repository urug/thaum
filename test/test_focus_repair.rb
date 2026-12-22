# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Focus repair (ADR 0003): when a repartition removes the focused Sigil,
# focus goes to a Codex's claim; else to the initial_focus of the innermost
# Octagram that enclosed it and is still in the tree, walking outward;
# else to the next surviving Sigil in the layer's Tab order.
class TestFocusRepair < Minitest::Test
  class Field
    include Thaum::Sigil

    attr_writer :focusable

    def initialize(name) = (@name = name)
    def focusable? = @focusable != false
    def inspect = "#<Field #{@name}>"
    def render(canvas:, theme:); end
  end

  # An Octagram holding a list of Members, any of which can be removed.
  class Group
    include Thaum::Octagram

    attr_reader :items

    def initialize(*items) = (@items = items)

    def remove(item)
      @items -= [item]
      repartition
    end

    def partition
      list = @items
      vertical { list.each { |item| region(height: 1) { item } } }
    end
  end

  # Members in a column; any of them can be removed.
  class Host
    include Thaum::App

    attr_accessor :items, :order

    def initialize(*items) = (@items = items)
    def focus_order = order&.call

    def remove(item)
      @items -= [item]
      repartition
    end

    def partition
      list = @items
      vertical do
        list.each { |item| region(height: 1) { item } }
        region(height: :fill) { nil }
      end
    end
  end

  # An overlay listing Sigils in a column; any of them can be removed.
  class ListOverlay
    include Thaum::Overlay

    def initialize(*items) = (@items = items)

    def remove(item)
      @items -= [item]
      repartition
    end

    def partition
      list = @items
      vertical do
        list.each { |item| region(height: 1) { item } }
        region(height: :fill) { nil }
      end
    end
  end

  def harness(app, &) = Thaum::Test::Harness.run(app, cols: 10, rows: 12, &)
  def fields(*names) = names.map { |n| Field.new(n) }

  def with_initial_focus(octagram, &)
    octagram.define_singleton_method(:initial_focus, &)
    octagram
  end

  # --- Octagram#initial_focus ---

  def test_initial_focus_defaults_to_the_sigil_tab_entry_lands_on
    a, b, x = fields(:a, :b, :x)
    group = Group.new(a, b)
    app = Host.new(group, x)
    app.order = -> { [x, b, a] }

    harness(app) do |h|
      assert_same b, group.initial_focus

      app.focus(x)
      h.key(:tab)
      assert_same group.initial_focus, h.focused
    end
  end

  def test_initial_focus_is_nil_with_nothing_focusable
    a = Field.new(:a)
    a.focusable = false
    group = Group.new(a)

    harness(Host.new(group, Field.new(:x))) do
      assert_nil group.initial_focus
    end
  end

  # ADR 0003 leaves Tab entry alone: it lands on the edge, whatever
  # initial_focus says.
  def test_tab_entering_an_octagram_ignores_its_initial_focus
    t1, t2, t3, done = fields(:t1, :t2, :t3, :done)
    tags = with_initial_focus(Group.new(t1, t2, t3)) { t2 }

    harness(Host.new(tags, done)) do |h|
      h.app.focus(done)
      h.key(:tab)
      assert_same t1, h.focused

      h.app.focus(done)
      h.key(:tab, shift: true)
      assert_same t3, h.focused
    end
  end

  # --- Removal inside an Octagram ---

  # The Tags example from ADR 0003: deleting the last tag keeps focus in Tags.
  def test_removing_the_focused_sigil_focuses_its_octagrams_initial_focus
    t1, t2, t3, done = fields(:t1, :t2, :t3, :done)
    tags = Group.new(t1, t2, t3)

    harness(Host.new(tags, done)) do |h|
      h.app.focus(t3)
      tags.remove(t3)

      assert_same t1, h.focused
    end
  end

  def test_an_octagram_that_overrides_initial_focus_gets_focus_there
    t1, t2, t3, done = fields(:t1, :t2, :t3, :done)
    tags = with_initial_focus(Group.new(t1, t2, t3)) { t2 }

    harness(Host.new(tags, done)) do |h|
      h.app.focus(t3)
      tags.remove(t3)

      assert_same t2, h.focused
    end
  end

  # The App repartitioning, not the Octagram, gets the same repair.
  def test_a_repartition_from_the_app_repairs_focus_the_same_way
    t1, t2, t3, done = fields(:t1, :t2, :t3, :done)
    tags = Group.new(t1, t2, t3)
    app = Host.new(tags, done)

    harness(app) do |h|
      app.focus(t3)
      tags.items.delete(t3)
      app.repartition

      assert_same t1, h.focused
    end
  end

  # An Octagram whose initial_focus is nil defers to the one around it.
  def test_an_initial_focus_of_nil_defers_to_the_enclosing_octagram
    i1, i2, o1, o2, done = fields(:i1, :i2, :o1, :o2, :done)
    inner = with_initial_focus(Group.new(i1, i2)) { nil }
    outer = with_initial_focus(Group.new(inner, o1, o2)) { o2 }

    harness(Host.new(outer, done)) do |h|
      h.app.focus(i2)
      inner.remove(i2)

      assert_same o2, h.focused
    end
  end

  # --- The layer root keeps the flat successor ---

  def test_removing_a_sigil_in_no_octagram_focuses_the_next_in_tab_order
    name, email, phone, save = fields(:name, :email, :phone, :save)
    app = Host.new(name, email, phone, save)

    harness(app) do |h|
      app.focus(phone)
      app.remove(phone)

      assert_same save, h.focused
    end
  end

  def test_removing_the_whole_octagram_falls_back_to_the_next_in_tab_order
    t1, t2, done, other = fields(:t1, :t2, :done, :other)
    tags = with_initial_focus(Group.new(t1, t2)) { t1 }
    app = Host.new(tags, done, other)

    harness(app) do |h|
      app.focus(t2)
      app.remove(tags)

      assert_same done, h.focused
    end
  end

  # An overlay is an Octagram, but as a layer root it keeps the flat rule:
  # its initial_focus (x) is for when it opens, not for repair.
  def test_removing_a_sigil_from_an_overlay_focuses_the_next_in_its_tab_order
    x, y, z = fields(:x, :y, :z)
    app = Host.new(Field.new(:a))

    harness(app) do |h|
      overlay = ListOverlay.new(x, y, z)
      app.summon(overlay)
      app.focus(y)
      overlay.remove(y)

      assert_same z, h.focused
    end
  end

  # A Group built anew by partition is a different object: the one that
  # held the removed Sigil left the tree, so the flat rule applies.
  def test_an_octagram_rebuilt_by_partition_does_not_count_as_surviving
    t1, t2, t3, done = fields(:t1, :t2, :t3, :done)
    tags = [t1, t2, t3]
    app = Host.new
    app.define_singleton_method(:partition) do
      group = Group.new(*tags)
      vertical do
        region(height: 3) { group }
        region(height: 1) { done }
      end
    end

    harness(app) do |h|
      app.focus(t3)
      tags.delete(t3)
      app.repartition

      assert_same done, h.focused
    end
  end

  # An Octagram that builds its Sigils anew in partition (as on a resize).
  class Form
    include Thaum::Octagram

    attr_reader :built

    def partition
      @built = %i[a b c].map { |n| Field.new(n) }
      list = @built
      vertical { list.each { |f| region(height: 1) { f } } }
    end
  end

  # When every Sigil was rebuilt into the same shape, focus keeps its slot
  # (c, not the Form's initial_focus, a), as it did before ADR 0003.
  def test_when_every_sigil_is_rebuilt_focus_keeps_its_slot_over_initial_focus
    form = Form.new

    harness(Host.new(form)) do |h|
      h.app.focus(form.built[2])
      form.repartition

      assert_same form.built[2], h.focused
    end
  end

  # A Sigil that survives (done) means not every Sigil was rebuilt, so the
  # surviving Form's initial_focus decides.
  def test_with_a_surviving_sigil_a_rebuilt_octagram_uses_its_initial_focus
    form = Form.new

    harness(Host.new(form, Field.new(:done))) do |h|
      h.app.focus(form.built[2])
      form.repartition

      assert_same form.built[0], h.focused
    end
  end

  # A Sigil that stays in the tree but is disabled during the repartition
  # still survives: the tree wasn't rebuilt, so initial_focus (a) decides,
  # not lost's slot in the same-shaped new order (b).
  def test_a_disabled_survivor_means_the_tree_was_not_rebuilt
    s, t, a, b = fields(:s, :t, :a, :b)
    group = Group.new(s, t)
    group.define_singleton_method(:partition) do
      s.focusable = false
      super()
    end

    harness(Host.new(group)) do |h|
      s.focusable = true
      h.app.focus(t)
      group.items.replace([s, a, b])
      group.repartition

      assert_same a, h.focused
    end
  end

  # --- A covered layer's remembered focus ---

  def test_a_covered_layers_remembered_focus_is_repaired_the_same_way
    t1, t2, t3, done = fields(:t1, :t2, :t3, :done)
    tags = Group.new(t1, t2, t3)
    app = Host.new(tags, done)

    harness(app) do |h|
      app.focus(t3)
      overlay = TestSupport::PlacedOverlay.new(Field.new(:in_overlay), width: 4)
      app.summon(overlay)
      tags.remove(t3)
      overlay.dismiss

      assert_same t1, h.focused
    end
  end

  # --- A bad initial_focus ---

  def test_an_initial_focus_outside_the_octagram_raises
    t1, t2, done = fields(:t1, :t2, :done)
    tags = with_initial_focus(Group.new(t1, t2)) { done }

    harness(Host.new(tags, done)) do |h|
      h.app.focus(t2)
      err = assert_raises(Thaum::FocusOrderError) { tags.remove(t2) }
      assert_match(/initial_focus/, err.message)
    end
  end

  def test_an_initial_focus_that_is_not_focusable_raises
    t1, t2, done = fields(:t1, :t2, :done)
    tags = with_initial_focus(Group.new(t1, t2)) { t1 }

    harness(Host.new(tags, done)) do |h|
      h.app.focus(t2)
      t1.focusable = false
      assert_raises(Thaum::FocusOrderError) { tags.remove(t2) }
    end
  end

  # The error doesn't leave the keyboard dead: focus still lands, by the
  # next rule (the flat successor), before the repartition raises.
  def test_a_bad_initial_focus_still_leaves_focus_on_the_next_rules_choice
    t1, t2, done = fields(:t1, :t2, :done)
    tags = with_initial_focus(Group.new(t1, t2)) { t1 }

    harness(Host.new(tags, done)) do |h|
      h.app.focus(t2)
      t1.focusable = false
      assert_raises(Thaum::FocusOrderError) { tags.remove(t2) }

      assert_same done, h.focused
    end
  end

  # A covered layer's bad initial_focus raises too, and its remembered
  # focus falls back the same way.
  def test_a_bad_initial_focus_in_a_covered_layer_raises_and_falls_back
    t1, t2, done = fields(:t1, :t2, :done)
    tags = with_initial_focus(Group.new(t1, t2)) { t1 }
    app = Host.new(tags, done)

    harness(app) do |h|
      app.focus(t2)
      overlay = TestSupport::PlacedOverlay.new(Field.new(:in_overlay), width: 4)
      app.summon(overlay)
      t1.focusable = false
      assert_raises(Thaum::FocusOrderError) { tags.remove(t2) }
      # Focusable again, t1 is what the App's own initial_focus would pick
      # if the remembered focus had not been repaired.
      t1.focusable = true
      overlay.dismiss

      assert_same done, h.focused
    end
  end

  # The checks that follow a repartition still run before the error is
  # raised: a focus_order the same pass broke is reported too, as the
  # FocusOrderError raised (validation runs first).
  def test_a_bad_initial_focus_does_not_skip_focus_order_validation
    t1, t2, done = fields(:t1, :t2, :done)
    tags = with_initial_focus(Group.new(t1, t2)) { done }
    app = Host.new(tags, done)
    app.order = -> { [t1, t2, done] }

    harness(app) do |h|
      h.app.focus(t2)
      err = assert_raises(Thaum::FocusOrderError) { tags.remove(t2) }
      assert_match(/focus_order is invalid/, err.message)
    end
  end
end
