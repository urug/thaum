# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# A join needs both neighbors to opt in. A one-sided join draws the shared
# edge twice (┌──┐──┐), so after partition the tree is checked and each
# one-sided join is logged once.
class TestPanelJoinCheck < Minitest::Test
  class RecordingSink
    attr_reader :lines

    def initialize = @lines = []
    def open = self
    def write(line) = (@lines << line) && nil
    def close = nil
  end

  class Host
    include Thaum::App

    attr_writer :layout

    def initialize(&layout)
      @layout = layout
    end

    def partition = instance_exec(&@layout)
  end

  def setup
    Thaum::Log.sink = (@sink = RecordingSink.new)
  end

  def teardown
    Thaum::Log.sink = nil
  end

  def text(content = "") = Thaum::Text.new(content: content)
  def panel(title, join) = Thaum::Panel.new(child: text, title: title, join: join)

  def side_by_side(left, right)
    proc do
      horizontal do
        region(width: 4)     { left }
        region(width: :fill) { right }
      end
    end
  end

  def stacked(upper, lower)
    proc do
      vertical do
        region(height: 3)     { upper }
        region(height: :fill) { lower }
      end
    end
  end

  def run_host(layout, cols: 10, rows: 6, &)
    Thaum::Test::Harness.run(Host.new(&layout), cols: cols, rows: rows, &)
  end

  def warnings = @sink.lines.grep(/WARN/)

  def test_panels_joined_on_both_sides_log_nothing
    run_host(side_by_side(panel("L", :right), panel("R", :left))) { nil }
    run_host(stacked(panel("U", :bottom), panel("D", :top))) { nil }
    assert_empty warnings
  end

  def test_a_right_join_whose_neighbor_does_not_join_back_is_logged
    run_host(side_by_side(panel("Files", :right), panel("Preview", []))) { nil }
    assert_equal 1, warnings.size
    assert_match(/Panel "Files" has join: :right, but the Panel to its right \("Preview"\) has no join: :left/,
                 warnings.first)
  end

  def test_a_left_join_whose_neighbor_does_not_join_back_is_logged
    run_host(side_by_side(panel("Files", []), panel("Preview", :left))) { nil }
    assert_equal 1, warnings.size
    assert_match(/Panel "Preview" has join: :left, but the Panel to its left \("Files"\) has no join: :right/,
                 warnings.first)
  end

  def test_one_sided_vertical_joins_are_logged
    run_host(stacked(panel("Up", :bottom), panel("Down", []))) { nil }
    run_host(stacked(panel("Up", []), panel("Down", :top))) { nil }
    assert_equal 2, warnings.size
    assert_match(/"Up" has join: :bottom, but the Panel below it \("Down"\) has no join: :top/, warnings[0])
    assert_match(/"Down" has join: :top, but the Panel above it \("Up"\) has no join: :bottom/, warnings[1])
  end

  def test_a_join_with_no_panel_on_that_side_is_logged
    layout = side_by_side(panel("Files", :right), text("not a panel"))
    run_host(layout) { nil }
    assert_equal 1, warnings.size
    assert_match(/Panel "Files" has join: :right, but no Panel is to its right/, warnings.first)
  end

  def test_an_untitled_panel_is_named_by_its_class
    run_host(side_by_side(panel(nil, :right), panel(nil, []))) { nil }
    assert_match(/Thaum::Panel has join: :right, but the Panel to its right \(Thaum::Panel\)/, warnings.first)
  end

  # Joined Panels in different plain Layouts are still neighbors: adjacency
  # is by rect, not by tree position.
  def test_neighbors_in_different_layouts_are_checked
    left  = panel("L", :right)
    right = panel("R", [])
    layout = proc do
      horizontal do
        region(width: 4)     { vertical { region(height: :fill) { left } } }
        region(width: :fill) { vertical { region(height: :fill) { right } } }
      end
    end
    run_host(layout) { nil }
    assert_equal 1, warnings.size
  end

  def test_each_one_sided_join_is_logged_once_across_resizes
    run_host(side_by_side(panel("Files", :right), panel("Preview", []))) do |h|
      h.resize(12, 6)
      GC.start
      h.resize(14, 7)
    end
    assert_equal 1, warnings.size
  end

  def test_a_one_sided_join_introduced_by_repartition_is_logged
    app = Host.new(&side_by_side(panel("L", :right), panel("R", :left)))
    Thaum::Test::Harness.run(app, cols: 10, rows: 6) do
      assert_empty warnings
      app.layout = side_by_side(panel("L2", :right), panel("R2", []))
      app.repartition
    end
    assert_equal 1, warnings.size
    assert_match(/"L2" has join: :right/, warnings.first)
  end

  # Holds one child it can swap, so a repartition can change one side of a
  # seam without touching the other.
  class Slot
    include Thaum::Octagram

    attr_writer :child

    def initialize(child) = @child = child
    def partition = vertical { region(height: :fill) { @child } }
  end

  # The check walks from the App, not from the repartitioned node: a join
  # outside the subtree can be left one-sided by a change inside it.
  def test_a_nested_repartition_checks_panels_outside_its_subtree
    slot = Slot.new(panel("R", :left))
    Thaum::Test::Harness.run(Host.new(&side_by_side(panel("L", :right), slot)), cols: 10, rows: 6) do
      assert_empty warnings
      slot.child = panel("R2", [])
      slot.repartition
    end
    assert_equal 1, warnings.size
    assert_match(/Panel "L" has join: :right, but the Panel to its right \("R2"\) has no join: :left/,
                 warnings.first)
  end

  # One lower Panel abuts two upper ones, each over part of its width.
  def test_two_panels_over_one_joined_all_round_log_nothing
    a = panel("A", %i[right bottom])
    b = panel("B", %i[left bottom])
    c = panel("C", :top)
    layout = proc do
      vertical do
        region(height: 3) do
          horizontal do
            region(width: 4)     { a }
            region(width: :fill) { b }
          end
        end
        region(height: :fill) { c }
      end
    end
    run_host(layout) { nil }
    assert_empty warnings
  end

  def test_one_of_two_panels_over_one_not_joining_back_is_logged
    a = panel("A", %i[right bottom])
    b = panel("B", :left)
    c = panel("C", :top)
    layout = proc do
      vertical do
        region(height: 3) do
          horizontal do
            region(width: 4)     { a }
            region(width: :fill) { b }
          end
        end
        region(height: :fill) { c }
      end
    end
    run_host(layout) { nil }
    assert_equal 1, warnings.size
    assert_match(/"C" has join: :top, but the Panel above it \("B"\) has no join: :bottom/, warnings.first)
  end

  # Outside an App a Panel has no neighbors to ask about (Panel#abutting
  # is []), so a joined side must not read as "nothing joins back".
  def test_an_octagram_partitioned_without_an_app_logs_nothing
    root = Class.new do
      include Thaum::Octagram

      def initialize(left, right)
        @left  = left
        @right = right
      end

      def partition
        horizontal do
          region(width: 4)     { @left }
          region(width: :fill) { @right }
        end
      end
    end.new(panel("L", :right), panel("R", :left))
    root.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 10, height: 6))
    Thaum::Panel::JoinCheck.validate(root)
    assert_empty warnings
  end

  # Titles reach stderr when no log is open: escape them so a title can't
  # send terminal controls or forge a log line.
  def test_a_title_with_control_characters_is_escaped
    run_host(side_by_side(panel("a\e[31mb\nWARN forged", :right), panel("R", []))) { nil }
    assert_equal 1, warnings.size
    refute_match(/[\e\n]/, warnings.first.chomp)
    assert_includes warnings.first, 'Panel "a\e[31mb\nWARN forged" has join: :right'
  end

  # A 0-width Panel between two joined ones draws nothing, so it is no
  # offender on their seam.
  def test_a_collapsed_neighbor_is_not_an_offender
    left   = panel("L", :right)
    hidden = panel("Hidden", [])
    right  = panel("R", :left)
    layout = proc do
      horizontal do
        region(width: 4)     { left }
        region(width: 0)     { hidden }
        region(width: :fill) { right }
      end
    end
    run_host(layout) { nil }
    assert_empty warnings
  end

  def test_a_collapsed_panel_is_not_checked
    collapsed = panel("C", :right)
    filler    = text
    layout = proc do
      horizontal do
        region(width: 0)     { collapsed }
        region(width: :fill) { filler }
      end
    end
    run_host(layout) { nil }
    assert_empty warnings
  end
end
