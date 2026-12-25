# frozen_string_literal: true

require "test_helper"

class TestReactive < Minitest::Test
  # Host class with a redraw counter standing in for the real, app-backed
  # request_redraw. Counting lets us assert dirty-on-change precisely.
  def counted_class
    Class.new do
      include Thaum::Sigil

      redraws_on :value

      attr_reader :redraws

      def initialize
        @redraws = 0
        @value = nil
      end

      def request_redraw = @redraws += 1
    end
  end

  def test_reader_returns_assigned_value
    obj = counted_class.new
    obj.value = 7

    assert_equal 7, obj.value
  end

  def test_writer_requests_redraw_on_change
    obj = counted_class.new
    obj.value = 1

    assert_equal 1, obj.redraws
  end

  def test_writer_does_not_request_redraw_on_equal_value
    obj = counted_class.new
    obj.value = 1
    obj.value = 1

    assert_equal 1, obj.redraws
  end

  def test_value_equality_not_identity
    obj = counted_class.new
    obj.value = [1, 2]
    obj.value = [1, 2] # distinct object, == equal

    assert_equal 1, obj.redraws
  end

  def test_writer_is_null_safe_before_mount
    klass = Class.new do
      include Thaum::Sigil

      redraws_on :value
    end
    obj = klass.new
    obj.value = 42 # no thaum_app set; must not raise

    assert_equal 42, obj.value
  end

  def test_multiple_names_each_get_accessors
    klass = Class.new do
      include Thaum::Sigil

      redraws_on :a, :b
    end
    obj = klass.new
    obj.a = 1
    obj.b = 2

    assert_equal [1, 2], [obj.a, obj.b]
  end

  def test_nil_assignment_over_a_value_requests_redraw
    obj = counted_class.new
    obj.value = 1
    obj.value = nil

    assert_equal 2, obj.redraws
    assert_nil obj.value
  end
end
