# frozen_string_literal: true

require "test_helper"
require "thaum/test"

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
    assert_raises(ArgumentError) { Thaum::Panel.new(child: Box.new, focus_group: :yes) }
  end

  class LoosePanel < Thaum::Panel
    focus_group false
  end

  def test_a_panel_subclass_can_decline_focus_group_for_all_its_instances
    box = Box.new

    refute_predicate LoosePanel.new(child: box), :focus_group?
    assert_predicate LoosePanel.new(child: box, focus_group: true), :focus_group?
    assert_predicate Thaum::Panel.new(child: box, focus_group: nil), :focus_group?
  end

  def test_focus_group_rejects_a_non_boolean
    assert_raises(ArgumentError) { Class.new { include Thaum::Octagram }.focus_group :yes }
  end

  def test_focus_group_on_a_sigil_or_overlay_class_raises
    assert_raises(ArgumentError) { Class.new { include Thaum::Sigil }.focus_group }
    assert_raises(ArgumentError) { Class.new { include Thaum::Overlay }.focus_group }
    assert_raises(ArgumentError) { Class.new(Dialog).focus_group }
  end

  def test_a_sigil_class_is_never_a_focus_group
    refute_predicate Box, :focus_group?
  end

  # --- Remembered focus ---

  class Field
    include Thaum::Sigil

    attr_writer :focusable

    def initialize(name) = (@name = name)
    def focusable? = @focusable != false
    def inspect = "#<Field #{@name}>"
    def render(canvas:, theme:); end
  end

  class Column
    include Thaum::Octagram

    focus_group

    def initialize(*items) = (@items = items)

    def partition
      list = @items
      vertical { list.each { |item| region(height: 1) { item } } }
    end
  end

  # Members in a column; `builder` (when given) builds them on every partition.
  class Host
    include Thaum::App

    attr_accessor :items

    def initialize(*items, builder: nil)
      @items = items
      @builder = builder
    end

    def partition
      list = @builder ? @builder.call : @items
      vertical { list.each { |item| region(height: 4) { item } } }
    end
  end

  class RecordingSink
    attr_reader :lines

    def initialize = @lines = []
    def open = self
    def write(line) = (@lines << line) && nil
    def close = nil
  end

  def fields(*names) = names.map { |n| Field.new(n) }

  def mount(app)
    app.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 20, height: 20))
    app.thaum_wire_sigils
    app
  end

  def test_focusing_a_sigil_inside_a_group_is_remembered_by_it_and_every_enclosing_group
    a, b, x = fields(:a, :b, :x)
    inner = Column.new(a, b)
    outer = Column.new(inner)
    app = mount(Host.new(outer, x))

    app.focus(b)

    assert_same b, inner.thaum_remembered_focus
    assert_same b, outer.thaum_remembered_focus
  end

  def test_a_group_that_is_not_a_focus_group_remembers_nothing
    a = Field.new(:a)
    plain = Class.new { include Thaum::Octagram }.new
    plain.define_singleton_method(:partition) { vertical { region(height: 1) { a } } }
    app = mount(Host.new(plain))

    app.focus(a)

    assert_nil plain.thaum_remembered_focus
  end

  def test_a_sigil_outside_every_layer_is_remembered_by_no_group
    a = Field.new(:a)
    group = Column.new(a)
    app = mount(Host.new(group))
    a.thaum_root = nil

    app.thaum_set_initial_focus(a)

    assert_nil group.thaum_remembered_focus
  end

  def test_initial_focus_at_startup_is_remembered
    b1, b2 = fields(:b1, :b2)
    panel = Thaum::Panel.new(child: Column.new(b1, b2))

    Thaum::Test::Harness.run(Host.new(panel), cols: 20, rows: 20) do |h|
      assert_same b1, h.focused
      assert_same b1, panel.thaum_remembered_focus
    end
  end

  def test_a_layer_getting_the_keyboard_back_remembers_the_restored_sigil
    a, b, x = fields(:a, :b, :x)
    group = Column.new(a, b)
    app = Host.new(group, x)
    overlay = Class.new do
      include Thaum::Overlay

      def initialize(item) = (@item = item)
      def partition = (item = @item) && vertical { region(height: 1) { item } }
    end.new(Field.new(:o))

    Thaum::Test::Harness.run(app, cols: 20, rows: 20) do |h|
      app.focus(b)
      group.thaum_remembered_focus = nil
      app.summon(overlay)
      h.key(:escape)

      assert_same b, h.focused
      assert_same b, group.thaum_remembered_focus
    end
  end

  def test_group_entry_prefers_the_remembered_sigil_then_initial_focus
    b1, b2, b3, x = fields(:b1, :b2, :b3, :x)
    group = Column.new(b1, b2, b3)
    group.define_singleton_method(:initial_focus) { b3 }
    app = mount(Host.new(group, x))

    app.focus(b2)
    app.focus(x)

    assert_same b2, app.thaum_group_entry(group)

    group.instance_variable_set(:@items, [b1, b3])
    group.repartition

    assert_same b3, app.thaum_group_entry(group)
  end

  def test_group_entry_ignores_a_remembered_sigil_that_moved_out_of_the_group
    b1, b2, x = fields(:b1, :b2, :x)
    group = Column.new(b1, b2)
    app = mount(Host.new(group, x))
    app.focus(b2)
    app.focus(x)

    group.instance_variable_set(:@items, [b1])
    app.items = [group, x, b2]
    app.repartition

    assert_same b1, app.thaum_group_entry(group)
  end

  def test_a_rebuilt_group_has_no_memory_and_tab_uses_initial_focus
    x = Field.new(:x)
    built = nil
    builder = lambda do
      built = Thaum::Panel.new(child: Column.new(*fields(:p1, :p2)))
      [built, x]
    end
    app = mount(Host.new(builder:))
    old = built
    app.focus(old.child.thaum_subtree_leaves.last)
    app.focus(x)
    Thaum::Log.sink = (sink = RecordingSink.new)

    app.repartition

    refute_same old, built
    assert_nil built.thaum_remembered_focus
    assert_same built.thaum_subtree_leaves.first, app.thaum_group_entry(built)
    assert_empty sink.lines
  ensure
    Thaum::Log.sink = nil
  end

  def test_a_broken_initial_focus_on_entry_warns_and_uses_the_edge
    a, b, outsider = fields(:a, :b, :outsider)
    group = Column.new(a, b)
    group.define_singleton_method(:initial_focus) { outsider }
    app = mount(Host.new(group, outsider))
    Thaum::Log.sink = (sink = RecordingSink.new)

    assert_same a, app.thaum_group_entry(group)
    assert_equal 1, sink.lines.size
    assert_match(/initial_focus/, sink.lines.first)
  ensure
    Thaum::Log.sink = nil
  end

  # --- Tab between groups ---

  # A plain Octagram stacking its members (not a focus group).
  class Stack
    include Thaum::Octagram

    def initialize(*items) = (@items = items)

    def partition
      list = @items
      vertical { list.each { |item| region(height: :fill) { item } } }
    end
  end

  class OnePanelOverlay
    include Thaum::Overlay

    def initialize(panel) = (@panel = panel)

    def partition
      panel = @panel
      vertical { region(height: :fill) { panel } }
    end
  end

  def panel(*items, **) = Thaum::Panel.new(child: Stack.new(*items), **)

  def press_tab(app, shift: false)
    app.focused_sigil.emit(Thaum::KeyEvent.new(key: :tab, shift:))
    app.focused_sigil
  end

  def tab_walk(app, start, times, shift: false)
    app.focus(start)
    [start] + Array.new(times) { press_tab(app, shift:) }
  end

  def test_only_a_group_with_no_focusable_group_inside_is_a_leaf_group
    a, b, c, dead = fields(:a, :b, :c, :dead)
    dead.focusable = false
    inner = panel(a)
    outer = Thaum::Panel.new(child: Stack.new(inner))
    around_dead = Thaum::Panel.new(child: Stack.new(c, panel(dead)))
    empty = Column.new
    overlay = OnePanelOverlay.new(panel(b))
    app = mount(Host.new(outer, around_dead, empty))

    assert_predicate inner, :thaum_leaf_focus_group?
    refute_predicate outer, :thaum_leaf_focus_group?
    assert_predicate around_dead, :thaum_leaf_focus_group?
    refute_predicate empty, :thaum_leaf_focus_group?
    refute_predicate outer.child, :thaum_leaf_focus_group?
    refute_predicate app, :thaum_leaf_focus_group?
    refute_predicate overlay, :thaum_leaf_focus_group?
  end

  def test_tab_crosses_a_panel_in_one_press
    input, check1, check2, radio, save, table = fields(:input, :check1, :check2, :radio, :save, :table)
    app = mount(Host.new(panel(input, check1, check2, radio, save), panel(table)))

    assert_equal [input, table, input], tab_walk(app, input, 2)
  end

  def test_tab_reentering_a_group_lands_on_the_remembered_sigil
    input, check, radio, save, table = fields(:input, :check, :radio, :save, :table)
    app = mount(Host.new(panel(input, check, radio, save), panel(table)))

    assert_equal [radio, table, radio], tab_walk(app, radio, 2)
    assert_equal [table, radio], tab_walk(app, table, 1, shift: true)
  end

  def test_first_tab_entry_uses_initial_focus
    b1, b2, b3, x = fields(:b1, :b2, :b3, :x)
    group = Column.new(b1, b2, b3)
    group.define_singleton_method(:initial_focus) { b2 }
    app = mount(Host.new(group, x))

    assert_equal [x, b2], tab_walk(app, x, 1)
  end

  def test_tab_skips_a_remembered_sigil_that_is_no_longer_focusable
    b1, b2, b3, x = fields(:b1, :b2, :b3, :x)
    group = Column.new(b1, b2, b3)
    group.define_singleton_method(:initial_focus) { b3 }
    app = mount(Host.new(group, x))
    app.focus(b2)
    app.focus(x)

    b2.focusable = false

    assert_equal [x, b3], tab_walk(app, x, 1)
  end

  def test_a_group_containing_groups_is_not_a_stop
    a1, a2, b1, b2 = fields(:a1, :a2, :b1, :b2)
    outer = Thaum::Panel.new(child: Stack.new(panel(a1, a2), panel(b1, b2)))
    app = mount(Host.new(outer))

    assert_equal [a1, b1, a1], tab_walk(app, a1, 2)
    assert_equal [b1, a1, b1], tab_walk(app, b1, 2, shift: true)
  end

  def test_tab_in_a_layer_whose_only_stop_is_one_group_steps_inside_it
    yes, maybe, no = fields(:yes, :maybe, :no)
    app = mount(Host.new(panel(yes, maybe, no)))

    assert_equal [yes, maybe, no, yes], tab_walk(app, yes, 3)
    assert_equal [yes, no, maybe, yes], tab_walk(app, yes, 3, shift: true)
  end

  def test_tab_in_an_overlay_whose_only_stop_is_one_group_steps_inside_it
    x, yes, maybe, no = fields(:x, :yes, :maybe, :no)
    app = Host.new(x)

    Thaum::Test::Harness.run(app, cols: 20, rows: 20) do |h|
      app.summon(OnePanelOverlay.new(panel(yes, maybe, no)))

      assert_equal [yes, maybe, no, yes], [h.focused] + Array.new(3) { h.key(:tab).focused }
      assert_equal [yes, no, maybe, yes], [h.focused] + Array.new(3) { h.key(:tab, shift: true).focused }
    end
  end

  # An Overlay's handler parent is the Sigil that summoned it, so the
  # search for the group Tab starts in must stop at the overlay.
  class StackOverlay
    include Thaum::Overlay

    def initialize(*items) = (@items = items)

    def partition
      list = @items
      vertical { list.each { |item| region(height: :fill) { item } } }
    end
  end

  def test_tab_in_an_overlay_summoned_from_inside_a_panel_ignores_the_panel
    opener, other, x, yes, no = fields(:opener, :other, :x, :yes, :no)
    app = Host.new(panel(opener, other), x)

    Thaum::Test::Harness.run(app, cols: 20, rows: 20) do |h|
      app.focus(opener)
      opener.summon(StackOverlay.new(yes, no))

      assert_equal [yes, no, yes], [h.focused] + Array.new(2) { h.key(:tab).focused }
      assert_equal [yes, no, yes], [h.focused] + Array.new(2) { h.key(:tab, shift: true).focused }
    end
  end

  def test_app_focus_order_ranks_groups_as_tab_stops
    a1, a2, b1, b2 = fields(:a1, :a2, :b1, :b2)
    app = Host.new(panel(a1, a2), panel(b1, b2))
    app.define_singleton_method(:focus_order) { [b1, b2, a1, a2] }
    mount(app)
    app.thaum_validate_focus_order_tree
    app.focus(a2)
    app.focus(b2)

    assert_equal [b2, a2, b2], tab_walk(app, b2, 2)
    app.focus(b1)

    assert_equal [b1, a2, b1], tab_walk(app, b1, 2)
  end

  def test_shift_tab_out_of_a_group_and_back_lands_on_the_remembered_sigil
    x, b1, b2, b3, y = fields(:x, :b1, :b2, :b3, :y)
    app = mount(Host.new(x, panel(b1, b2, b3), y))

    assert_equal [b2, x], tab_walk(app, b2, 1, shift: true)
    assert_same b2, press_tab(app)
    assert_equal [b2, x, y, b2], tab_walk(app, b2, 3, shift: true)
  end

  def test_opted_out_panel_keeps_todays_tab_order
    a, b, c, x = fields(:a, :b, :c, :x)
    app = mount(Host.new(panel(a, b, c, focus_group: false), x))

    assert_equal [a, b, c, x, a], tab_walk(app, a, 4)
  end

  # Tab entering a plain Octagram lands on its edge, never on the Sigil
  # focused there earlier, even beside a focus group.
  def test_plain_octagrams_still_enter_at_their_edge
    street, city, zip, save, table = fields(:street, :city, :zip, :save, :table)
    app = mount(Host.new(Stack.new(street, city, zip), save, panel(table)))

    app.focus(city)

    assert_equal [save, zip], tab_walk(app, save, 1, shift: true)
    app.focus(city)

    assert_equal [table, street], tab_walk(app, table, 1)
  end

  # --- Harness-driven: memory across repartition, Codex pages, the mouse ---

  class Col
    include Thaum::Octagram

    def initialize(*items) = (@items = items)

    def partition
      list = @items
      vertical { list.each { |item| region(height: 1) { item } } }
    end
  end

  # Panels built once, in initialize, as docs/focus.md says to.
  class MemoApp
    include Thaum::App

    event_mapping Thaum::Button::PressedEvent => :ignore_event

    attr_reader :a1, :a2, :a3, :b

    def initialize
      @a1, @a2, @a3, @b = %w[a1 a2 a3 b].map { |label| Thaum::Button.new(label:) }
      @panel_a = Thaum::Panel.new(child: Col.new(@a1, @a2, @a3), title: "A")
      @panel_b = Thaum::Panel.new(child: @b, title: "B")
    end

    def ignore_event(_event); end

    def partition
      a = @panel_a
      b = @panel_b
      horizontal do
        region(width: 20) { a }
        region(width: :fill) { b }
      end
    end
  end

  def test_a_panel_built_once_keeps_its_remembered_sigil_across_repartition
    app = MemoApp.new
    Thaum::Test::Harness.run(app, cols: 40, rows: 8) do |h|
      h.key(:down)
      h.key(:down)

      assert_same app.a3, h.focused
      app.repartition
      h.key(:tab)

      assert_same app.b, h.focused
      app.repartition
      h.key(:tab)

      assert_same app.a3, h.focused
    end
  end

  def test_a_mouse_click_on_a_sigil_inside_a_group_updates_its_memory
    app = MemoApp.new
    Thaum::Test::Harness.run(app, cols: 40, rows: 8) do |h|
      assert_same app.a1, h.focused
      h.mouse(action: :press, button: :left, x: 2, y: 3) # a3, one row in from the border per side
      h.mouse(action: :release, button: :left, x: 2, y: 3)

      assert_same app.a3, h.focused
      h.key(:tab)

      assert_same app.b, h.focused
      h.key(:tab)

      assert_same app.a3, h.focused
    end
  end

  class FormPage < Thaum::Panel
    attr_reader :first, :second

    def initialize(name)
      @first  = Thaum::Button.new(label: "#{name}1")
      @second = Thaum::Button.new(label: "#{name}2")
      super(child: Col.new(@first, @second))
    end
  end

  class Pages
    include Thaum::Codex

    page(:a) { FormPage.new("a") }
    page(:b) { FormPage.new("b") }
  end

  class PagesApp
    include Thaum::App

    event_mapping Thaum::Codex::TurnedEvent => :ignore_event

    attr_reader :codex, :x

    def initialize
      @codex = Pages.new
      @x     = Thaum::Button.new(label: "x")
      @x_panel = Thaum::Panel.new(child: @x)
    end

    def ignore_event(_event); end

    def partition
      codex = @codex
      x_panel = @x_panel
      horizontal do
        region(width: 20) { codex }
        region(width: :fill) { x_panel }
      end
    end
  end

  # The remembered Sigil leaves the tree with its Codex page and comes back
  # with it: it counts again, where initial_focus would have been used.
  def test_a_sigil_back_with_its_codex_page_counts_again_for_tab_entry
    app = PagesApp.new
    Thaum::Test::Harness.run(app, cols: 40, rows: 6) do |h|
      h.key(:down)
      h.key(:tab)

      assert_same app.x, h.focused
      app.codex.turn_to(page: :b)
      app.codex.turn_to(page: :a)

      assert_same app.x, h.focused
      h.key(:tab)

      assert_equal "a2", h.focused.label
    end
  end
end
