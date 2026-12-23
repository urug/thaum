# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Layout records the shape of each partition (the splits and the regions in
# them) so focus can follow the layout. Nothing reads it yet but the tests.
class TestPartitionShape < Minitest::Test
  Shape = Thaum::PartitionShape

  class Field
    include Thaum::Sigil

    def initialize(name) = (@name = name)
    def inspect = "#<Field #{@name}>"
    def render(canvas:, theme:); end
  end

  # An App whose partition is the block given to .new, run in its context.
  class Host
    include Thaum::App

    def initialize(&layout) = (@layout = layout)
    def partition = instance_exec(&@layout)
  end

  def mount(app)
    app.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 40, height: 20))
    app
  end

  def test_the_shape_is_empty_before_the_first_partition
    assert_empty Host.new { nil }.thaum_partition_shape
  end

  def test_vertical_records_rows_in_order
    a = Field.new(:a)
    b = Field.new(:b)
    app = mount(Host.new do
      vertical do
        region(height: 1) { a }
        region(height: 1) { b }
      end
    end)

    assert_equal [Shape.new(axis: :rows, regions: [[a], [b]])], app.thaum_partition_shape
  end

  def test_nested_horizontal_inside_vertical
    name, notify, beta, plan, save, cancel = %i[name notify beta plan save cancel].map { |n| Field.new(n) }
    app = mount(Host.new do
      vertical do
        region(height: 1) { name }
        region(height: 1) { notify }
        region(height: 1) { beta }
        region(height: 1) { plan }
        region(height: 1) do
          horizontal do
            region(width: 6) { save }
            region(width: 6) { cancel }
            region(width: :fill) { nil }
          end
        end
      end
    end)

    expected = Shape.new(axis: :rows, regions: [
                           [name], [notify], [beta], [plan],
                           [Shape.new(axis: :cols, regions: [[save], [cancel], []])]
                         ])

    assert_equal [expected], app.thaum_partition_shape
  end

  def test_a_region_whose_block_returns_nil_records_nothing
    a = Field.new(:a)
    app = mount(Host.new do
      vertical do
        region(height: 1) { nil }
        region(height: 1) { a }
      end
    end)

    assert_equal [Shape.new(axis: :rows, regions: [[], [a]])], app.thaum_partition_shape
  end

  def test_a_content_region_is_recorded_once_where_it_is_placed
    a = Field.new(:a)
    b = Field.new(:b)
    calls = 0
    app = mount(Host.new do
      vertical do
        region(height: :content) { (calls += 1) && a }
        region(height: :fill) { b }
      end
    end)

    assert_equal [Shape.new(axis: :rows, regions: [[a], [b]])], app.thaum_partition_shape
    assert_equal 1, calls
  end

  def test_an_octagram_region_records_the_octagram_not_its_insides
    inside = Field.new(:inside)
    panel = Thaum::Panel.new(child: inside)
    app = mount(Host.new { vertical { region(height: :fill) { panel } } })

    assert_equal [Shape.new(axis: :rows, regions: [[panel]])], app.thaum_partition_shape
    assert_equal [Shape.new(axis: :rows, regions: [[inside]])], panel.thaum_partition_shape
  end

  class BoxOverlay
    include Thaum::Overlay

    attr_reader :box

    def initialize(kind, anchor = nil)
      @box = Field.new(:box)
      @kind = kind
      @anchor = anchor
    end

    def partition
      box = @box
      case @kind
      when :centered then centered(width: 4, height: 2) { box }
      when :nested then centered(width: 6, height: 4) { vertical { region(height: :fill) { box } } }
      else send(@kind, @anchor, width: 4, height: 2) { box }
      end
    end
  end

  def summon(kind, anchor = nil)
    app = Host.new { vertical { region(height: :fill) { nil } } }
    overlay = BoxOverlay.new(kind, anchor)
    Thaum::Test::Harness.run(app, cols: 20, rows: 10) { app.summon(overlay) }
    overlay
  end

  def test_overlay_placement_helpers_record_their_member
    overlay = summon(:centered)

    assert_equal [overlay.box], overlay.thaum_partition_shape
  end

  def test_anchored_placement_helpers_record_their_member
    anchor = Thaum::Rect.new(x: 2, y: 2, width: 3, height: 1)
    %i[below above beside].each do |helper|
      overlay = summon(helper, anchor)

      assert_equal [overlay.box], overlay.thaum_partition_shape, helper.to_s
    end
  end

  def test_a_block_that_lays_out_inside_a_helper_records_its_own_split
    overlay = summon(:nested)

    assert_equal [Shape.new(axis: :rows, regions: [[overlay.box]])], overlay.thaum_partition_shape
  end

  def test_a_raising_partition_restores_the_previous_shape
    a = Field.new(:a)
    b = Field.new(:b)
    fail_next = false
    app = mount(Host.new do
      vertical do
        region(height: 1) { a }
        region(height: 1) { fail_next ? raise("boom") : b }
      end
    end)
    before = app.thaum_partition_shape

    fail_next = true
    assert_raises(RuntimeError) { app.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 40, height: 20)) }

    assert_equal [Shape.new(axis: :rows, regions: [[a], [b]])], before
    assert_equal before, app.thaum_partition_shape
  end

  # A repartition that raises in a later sibling puts back the shape of an
  # earlier one that had already re-run (thaum_partition_state).
  def test_a_failed_repartition_restores_the_shapes_of_nested_octagrams_that_already_ran
    a = Field.new(:a)
    b = Field.new(:b)
    turn = 0
    first = Class.new do
      include Thaum::Octagram

      define_method(:partition) do
        item = turn.zero? ? a : b
        vertical { region(height: 1) { item } }
      end
    end.new
    second = Class.new do
      include Thaum::Octagram

      define_method(:partition) do
        raise "boom" if turn.positive?

        vertical { region(height: 1) { nil } }
      end
    end.new
    app = Host.new do
      vertical do
        region(height: 1) { first }
        region(height: 1) { second }
      end
    end

    Thaum::Test::Harness.run(app, cols: 20, rows: 10) do
      turn = 1
      capture_io { app.repartition }
    end

    assert_equal [Shape.new(axis: :rows, regions: [[a]])], first.thaum_partition_shape
  end

  def test_a_second_partition_replaces_the_shape
    items = [Field.new(:a)]
    app = Host.new { vertical { items.each { |i| region(height: 1) { i } } } }
    mount(app)
    items << Field.new(:b)
    mount(app)

    assert_equal [Shape.new(axis: :rows, regions: items.map { |i| [i] })], app.thaum_partition_shape
  end
end
