# frozen_string_literal: true

require "test_helper"

# region(height: :content) / region(width: :content): a region as big as
# what its node says it wants, through the optional content_size hook.
class TestLayoutContent < Minitest::Test
  class Plain
    include Thaum::Sigil
  end

  # A Sigil that wants a fixed size, and remembers the room it was offered.
  class Measured
    include Thaum::Sigil

    attr_reader :offered

    def initialize(**want) = (@want = want)

    def content_size(width:, height:)
      @offered = { width:, height: }
      @want
    end
  end

  def layout(width: 80, height: 24, &partition)
    app = Class.new do
      include Thaum::App

      define_method(:partition, &partition)
    end.new
    app.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width:, height:))
    app
  end

  def box(sigil) = sigil.rect.then { |r| [r.x, r.y, r.width, r.height] }

  def test_content_height_in_a_vertical
    a = Measured.new(width: 7, height: 3)
    b = Plain.new
    layout do
      vertical do
        region(height: :content) { a }
        region(height: :fill) { b }
      end
    end

    assert_equal [0, 0, 80, 3], box(a)
    assert_equal [0, 3, 80, 21], box(b)
  end

  def test_content_width_in_a_horizontal
    a = Measured.new(width: 7, height: 3)
    b = Plain.new
    layout do
      horizontal do
        region(width: :fill) { b }
        region(width: :content) { a }
      end
    end

    assert_equal [73, 0, 7, 24], box(a)
  end

  def test_the_node_is_offered_the_parent_inside_its_padding
    a = Measured.new(height: 1)
    layout do
      vertical(gap: 1) do
        region(height: 2) { Plain.new }
        region(height: :content, padding: { left: 2, top: 1 }) { a }
      end
    end

    assert_equal({ width: 78, height: 23 }, a.offered)
  end

  def test_padding_is_added_around_the_content
    a = Measured.new(height: 3)
    b = Plain.new
    layout do
      vertical do
        region(height: :content, padding: 1) { a }
        region(height: :fill) { b }
      end
    end

    assert_equal [1, 1, 78, 3], box(a)
    assert_equal [0, 5, 80, 19], box(b)
  end

  def test_a_node_without_content_size_is_sized_as_a_fill
    a = Plain.new
    b = Plain.new
    layout do
      vertical do
        region(height: :content) { a }
        region(height: :fill) { b }
      end
    end

    assert_equal [12, 12], [a.rect.height, b.rect.height]
  end

  def test_a_nil_answer_for_the_axis_is_sized_as_a_fill
    a = Measured.new(width: 4, height: nil)
    b = Plain.new
    layout do
      vertical do
        region(height: :content) { a }
        region(height: :fill) { b }
      end
    end

    assert_equal [12, 12], [a.rect.height, b.rect.height]
  end

  def test_cross_axis_content_placed_by_region_align
    a = Measured.new(width: 10, height: 1)
    b = Measured.new(width: 10, height: 1)
    layout do
      vertical do
        region(height: 1, width: :content, align: :center) { a }
        region(height: :content, width: :content, align: :right, padding: { right: 1 }) { b }
      end
    end

    assert_equal [35, 0, 10, 1], box(a)
    assert_equal [69, 1, 10, 1], box(b)
  end

  def test_a_cross_axis_size_other_than_content_still_raises
    err = assert_raises(Thaum::LayoutError) { layout { vertical { region(height: 1, width: 5) { Plain.new } } } }
    assert_match(/region\(width:\) is invalid inside vertical/, err.message)
  end

  def test_the_block_runs_once_per_pass
    calls = 0
    a = Measured.new(height: 2)
    layout do
      vertical do
        region(height: :content) do
          calls += 1
          a
        end
      end
    end

    assert_equal 1, calls
  end

  def test_a_content_block_that_lays_out_raises
    err = assert_raises(Thaum::LayoutError) do
      layout { vertical { region(height: :content) { horizontal { region(width: 1) { Plain.new } } } } }
    end
    assert_match(/:content/, err.message)
  end

  def test_a_bad_measurement_raises
    [{ height: -1 }, { height: 1.5 }, [1, 2], nil].each do |bad|
      a = Measured.new
      a.define_singleton_method(:content_size) { |**| bad }
      err = assert_raises(Thaum::LayoutError, bad.inspect) { layout { vertical { region(height: :content) { a } } } }
      assert_match(/content_size/, err.message)
    end
  end

  # An Octagram's content_size is its whole size, partition_inset included:
  # the inset comes out of the region it gets, not on top of it.
  class Framed
    include Thaum::Octagram

    attr_reader :child

    def initialize = (@child = Plain.new)
    def partition = vertical { region(height: :fill) { @child } }
    def partition_inset = { top: 1, bottom: 1, left: 1, right: 1 }
    def content_size(**) = { width: nil, height: 3 }
  end

  def test_an_octagram_with_content_size
    framed = Framed.new
    rest = Plain.new
    layout do
      vertical do
        region(height: :content, padding: { top: 1 }) { framed }
        region(height: :fill) { rest }
      end
    end

    assert_equal [0, 1, 80, 3], box(framed)
    assert_equal [1, 2, 78, 1], box(framed.child)
    assert_equal [0, 4, 80, 20], box(rest)
  end
end
