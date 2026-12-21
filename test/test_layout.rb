# frozen_string_literal: true

require "test_helper"

class TestLayout < Minitest::Test
  class FakeSigil
    include Thaum::Sigil

    attr_reader :name

    def initialize(name) = (@name = name)
  end

  class HorizApp
    include Thaum::App

    def initialize
      @left  = FakeSigil.new(:left)
      @right = FakeSigil.new(:right)
    end

    attr_reader :left, :right

    def partition
      horizontal do
        region(width: 30)    { @left }
        region(width: :fill) { @right }
      end
    end
  end

  class VertApp
    include Thaum::App

    def initialize
      @top    = FakeSigil.new(:top)
      @middle = FakeSigil.new(:middle)
      @bottom = FakeSigil.new(:bottom)
    end

    attr_reader :top, :middle, :bottom

    def partition
      vertical do
        region(height: 1)     { @top }
        region(height: :fill) { @middle }
        region(height: 1)     { @bottom }
      end
    end
  end

  class NestedApp
    include Thaum::App

    def initialize
      @sidebar = FakeSigil.new(:sidebar)
      @main    = FakeSigil.new(:main)
      @status  = FakeSigil.new(:status)
    end

    attr_reader :sidebar, :main, :status

    def partition
      vertical do
        region(height: :fill) { workspace }
        region(height: 1)     { @status }
      end
    end

    private

    def workspace
      horizontal do
        region(width: 20)    { @sidebar }
        region(width: :fill) { @main }
      end
    end
  end

  def test_horizontal_assigns_widths
    app  = HorizApp.new
    rect = Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24)
    app.thaum_run_partition(rect: rect)

    assert_equal 30, app.left.rect.width
    assert_equal 50, app.right.rect.width
  end

  def test_horizontal_assigns_x_positions
    app  = HorizApp.new
    rect = Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24)
    app.thaum_run_partition(rect: rect)

    assert_equal 0,  app.left.rect.x
    assert_equal 30, app.right.rect.x
  end

  def test_horizontal_full_height_passed_through
    app  = HorizApp.new
    rect = Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24)
    app.thaum_run_partition(rect: rect)

    assert_equal 24, app.left.rect.height
    assert_equal 24, app.right.rect.height
  end

  def test_vertical_assigns_heights
    app  = VertApp.new
    rect = Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24)
    app.thaum_run_partition(rect: rect)

    assert_equal 1,  app.top.rect.height
    assert_equal 22, app.middle.rect.height
    assert_equal 1,  app.bottom.rect.height
  end

  def test_vertical_assigns_y_positions
    app  = VertApp.new
    rect = Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24)
    app.thaum_run_partition(rect: rect)

    assert_equal 0,  app.top.rect.y
    assert_equal 1,  app.middle.rect.y
    assert_equal 23, app.bottom.rect.y
  end

  def test_leaf_sigils_collected_in_order
    app  = HorizApp.new
    rect = Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24)
    app.thaum_run_partition(rect: rect)

    assert_equal [app.left, app.right], app.thaum_leaf_sigils
  end

  def test_nested_layout_via_helper_method
    app  = NestedApp.new
    rect = Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24)
    app.thaum_run_partition(rect: rect)

    assert_equal [app.sidebar, app.main, app.status], app.thaum_leaf_sigils
    assert_equal 20, app.sidebar.rect.width
    assert_equal 60, app.main.rect.width
    assert_equal 1,  app.status.rect.height
  end

  def test_percentage_width
    klass = Class.new do
      include Thaum::App

      def initialize
        @a = FakeSigil.new(:a)
        @b = FakeSigil.new(:b)
      end

      attr_reader :a, :b

      def partition
        horizontal do
          region(width: "25%") { @a }
          region(width: :fill) { @b }
        end
      end
    end

    app  = klass.new
    rect = Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24)
    app.thaum_run_partition(rect: rect)

    assert_equal 20, app.a.rect.width
    assert_equal 60, app.b.rect.width
  end

  def test_height_inside_horizontal_raises_layout_error
    klass = Class.new do
      include Thaum::App

      def initialize = (@s = FakeSigil.new(:s))

      def partition
        horizontal do
          region(height: 5) { @s }
        end
      end
    end

    err = assert_raises(Thaum::LayoutError) do
      klass.new.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24))
    end
    assert_match(/height:/, err.message)
    assert_match(/horizontal/, err.message)
  end

  def test_width_inside_vertical_raises_layout_error
    klass = Class.new do
      include Thaum::App

      def initialize = (@s = FakeSigil.new(:s))

      def partition
        vertical do
          region(width: 5) { @s }
        end
      end
    end

    err = assert_raises(Thaum::LayoutError) do
      klass.new.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24))
    end
    assert_match(/width:/, err.message)
    assert_match(/vertical/, err.message)
  end

  def gap_app(gap)
    Class.new do
      include Thaum::App

      define_method(:initialize) do
        @a = FakeSigil.new(:a)
        @b = FakeSigil.new(:b)
        @c = FakeSigil.new(:c)
        @d = FakeSigil.new(:d)
      end

      attr_reader :a, :b, :c, :d

      define_method(:partition) do
        vertical(gap:) do
          region(height: 2)     { @a }
          region(height: :fill) do
            horizontal(gap:) do
              region(width: :fill) { @b }
              region(width: :fill) { @c }
            end
          end
          region(height: 1) { @d }
        end
      end
    end.new
  end

  def test_gap_on_vertical_and_horizontal
    app = gap_app(1)
    app.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 81, height: 24))

    all = [app.a, app.b, app.c, app.d].map(&:rect)

    assert_equal [0, 3, 3, 23], all.map(&:y)
    assert_equal [2, 19, 19, 1], all.map(&:height)
    assert_equal [0, 41], all[1, 2].map(&:x)
    assert_equal [40, 40], all[1, 2].map(&:width)
  end

  def test_gap_must_be_a_non_negative_integer
    err = assert_raises(Thaum::LayoutError) do
      gap_app(-1).thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24))
    end
    assert_match(/gap:/, err.message)
  end

  def padded_app(padding)
    Class.new do
      include Thaum::App

      define_method(:initialize) do
        @a = FakeSigil.new(:a)
        @b = FakeSigil.new(:b)
        @c = FakeSigil.new(:c)
      end

      attr_reader :a, :b, :c

      define_method(:partition) do
        vertical do
          region(height: 4, padding:) { @a }
          region(height: :fill, padding:) do
            horizontal do
              region(width: 10) { @b }
              region(width: :fill) { @c }
            end
          end
        end
      end
    end.new
  end

  def test_region_padding_insets_its_child
    app = padded_app(1)
    app.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24))
    r = app.a.rect

    assert_equal [1, 1, 78, 2], [r.x, r.y, r.width, r.height]
  end

  def test_region_padding_insets_a_layout_laid_out_in_its_block
    app = padded_app({ left: 2, top: 1 })
    app.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24))

    assert_equal [2, 5, 10, 19], [app.b.rect.x, app.b.rect.y, app.b.rect.width, app.b.rect.height]
    assert_equal [12, 5, 68, 19], [app.c.rect.x, app.c.rect.y, app.c.rect.width, app.c.rect.height]
  end

  def test_region_padding_must_be_valid
    err = assert_raises(Thaum::LayoutError) do
      padded_app(-1).thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24))
    end
    assert_match(/padding:/, err.message)
  end

  def test_align_centers_a_fixed_box_on_both_axes
    box = FakeSigil.new(:box)
    app = Class.new do
      include Thaum::App

      define_method(:partition) do
        vertical(align: :center) do
          region(height: 4) do
            horizontal(align: :center) { region(width: 20) { box } }
          end
        end
      end
    end.new
    app.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24))

    assert_equal [30, 10, 20, 4], [box.rect.x, box.rect.y, box.rect.width, box.rect.height]
  end

  def test_align_word_of_the_other_axis_raises
    app = Class.new do
      include Thaum::App

      def partition = vertical(align: :right) { region(height: 1) { FakeSigil.new(:s) } }
    end.new

    err = assert_raises(Thaum::LayoutError) do
      app.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24))
    end
    assert_match(/align: :right is not supported in vertical/, err.message)
  end
end
