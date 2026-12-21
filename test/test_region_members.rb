# frozen_string_literal: true

require "test_helper"

# What a region may hold: a Member, a Sigil or an Octagram (see GLOSSARY.md
# and docs/domain/invariants.md). An Overlay is opened with summon, never
# placed; an App is a root, never placed; and a class that includes Layout
# without Octagram is not a Member, so placing any of them raises.
class TestRegionMembers < Minitest::Test
  class Leaf
    include Thaum::Sigil
  end

  class Dialog
    include Thaum::Overlay

    def partition = vertical { region(height: :fill) { nil } }
  end

  class Group
    include Thaum::Octagram

    def initialize = (@leaf = Leaf.new)
    def partition = vertical { region(height: :fill) { @leaf } }
  end

  def rect = Thaum::Rect.new(x: 0, y: 0, width: 40, height: 10)

  # An App whose one region holds whatever `member` returns.
  def host(&member)
    Class.new do
      include Thaum::App

      define_method(:partition) { vertical { region(height: :fill) { member.call } } }
    end.new
  end

  def layout_only_class
    Class.new do
      include Thaum::Layout

      def initialize = (@leaf = Leaf.new)
      def partition = vertical { region(height: :fill) { @leaf } }
    end
  end

  def test_an_overlay_placed_in_a_region_raises
    app = host { Dialog.new }

    err = assert_raises(Thaum::LayoutError) { app.thaum_run_partition(rect:) }
    assert_match(/Dialog/, err.message)
    assert_match(/summon/, err.message)
  end

  def test_a_layout_only_class_placed_in_a_region_raises
    klass = layout_only_class
    app = host { klass.new }

    err = assert_raises(Thaum::LayoutError) { app.thaum_run_partition(rect:) }
    assert_match(/Thaum::Octagram/, err.message)
  end

  def test_an_app_placed_in_a_region_raises
    inner = host { nil }
    app = host { inner }

    err = assert_raises(Thaum::LayoutError) { app.thaum_run_partition(rect:) }
    assert_match(/App/, err.message)
  end

  # Only placement is refused: a Layout-only class partitioned on its own,
  # as a root, still lays out its children.
  def test_a_layout_only_class_can_still_be_partitioned_as_a_root
    root = layout_only_class.new

    assert_equal 1, root.thaum_run_partition(rect:).size
  end

  def test_sigils_octagrams_and_empty_regions_place_silently
    [Leaf, Group].each do |klass|
      _, err = capture_io { host { klass.new }.thaum_run_partition(rect:) }
      assert_empty err, "#{klass} placed silently"
    end
    _, err = capture_io { host { nil }.thaum_run_partition(rect:) }
    assert_empty err
  end
end
