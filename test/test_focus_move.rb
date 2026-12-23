# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# FocusMove.target answers which Sigil an arrow moves focus to inside a
# focus group, following the group's recorded partition: ↑/↓ between the
# regions of a vertical split, ←/→ between those of a horizontal one. It
# reads the tree and moves nothing.
class TestFocusMove < Minitest::Test
  class Box
    include Thaum::Sigil

    attr_writer :focusable

    def initialize(label, focusable: true)
      @label = label
      @focusable = focusable
    end

    def focusable? = @focusable
    def inspect = "#<Box #{@label}>"
  end

  # name, notify, beta and plan stacked, with save and cancel side by side
  # beneath them.
  class Form
    include Thaum::Octagram

    attr_reader :name, :notify, :beta, :plan, :save, :cancel
    attr_accessor :order

    def initialize
      @name, @notify, @beta, @plan, @save, @cancel = %i[name notify beta plan save cancel].map { |n| Box.new(n) }
    end

    def focus_order = @order

    def partition
      vertical do
        [name, notify, beta, plan].each { |s| region(height: 1) { s } }
        region(height: 1) do
          horizontal do
            region(width: 6) { save }
            region(width: 6) { cancel }
          end
        end
      end
    end
  end

  # An Octagram whose partition is the block given to .new, run in its context.
  class Host
    include Thaum::Octagram

    def initialize(&layout) = (@layout = layout)
    def partition = instance_exec(&@layout)
  end

  class HostApp
    include Thaum::App

    attr_accessor :order

    def initialize(child) = (@child = child)
    def focus_order = @order
    def partition = vertical { region(height: :fill) { @child } }
  end

  def mount(child)
    app = HostApp.new(child)
    app.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24))
    app.thaum_wire_sigils
    app
  end

  def target(group, from, direction) = Thaum::FocusMove.target(group:, from:, direction:)

  # Every arrow-step from `from` in `direction`, until the move answers nil.
  # Stops after 20 steps, so a move that wraps fails the test, not hangs it.
  def walk(group, from, direction)
    path = [from]
    while path.size <= 20 && (step = target(group, path.last, direction))
      path << step
    end
    path
  end

  def test_down_and_up_step_through_a_vertical_stack
    form = Form.new
    mount(form)

    assert_equal [form.name, form.notify, form.beta, form.plan, form.save], walk(form, form.name, :down)
    assert_equal [form.plan, form.beta, form.notify, form.name], walk(form, form.plan, :up)
  end

  def test_left_and_right_move_within_a_row
    form = Form.new
    mount(form)

    assert_same form.cancel, target(form, form.save, :right)
    assert_same form.save, target(form, form.cancel, :left)
    assert_nil target(form, form.save, :left)
    assert_nil target(form, form.cancel, :right)
    assert_nil target(form, form.name, :right)
  end

  def test_down_into_a_row_enters_its_first_region_and_up_out_of_it
    form = Form.new
    mount(form)

    assert_same form.save, target(form, form.plan, :down)
    assert_same form.plan, target(form, form.cancel, :up)
    assert_same form.plan, target(form, form.save, :up)
  end

  def test_nested_plain_octagrams_are_transparent
    form = Form.new
    panel = Thaum::Panel.new(child: form)
    mount(panel)

    assert_equal [form.name, form.notify, form.beta, form.plan, form.save], walk(panel, form.name, :down)
    assert_same form.cancel, target(panel, form.save, :right)
    assert_same form.plan, target(panel, form.cancel, :up)
    assert_nil target(panel, form.cancel, :down)
  end

  def test_arrows_skip_regions_with_nothing_focusable
    top = Thaum::Button.new(label: "top")
    bottom = Thaum::Button.new(label: "bottom")
    left = Thaum::Button.new(label: "left")
    right = Thaum::Button.new(label: "right")
    bar = Thaum::ProgressBar.new
    spinner = Thaum::Spinner.new
    empty = Host.new { nil }
    host = Host.new do
      vertical do
        region(height: 1) { top }
        region(height: 1) { bar }
        region(height: 1) { spinner }
        region(height: 1) { nil }
        region(height: 1) { empty }
        region(height: 1) do
          horizontal do
            region(width: 8) { left }
            region(width: 8) { Thaum::Spinner.new }
            region(width: 8) { Host.new { nil } }
            region(width: 8) { right }
          end
        end
        region(height: 1) { bottom }
      end
    end
    mount(host)

    assert_same left, target(host, top, :down)
    assert_same top, target(host, left, :up)
    assert_same right, target(host, left, :right)
    assert_same left, target(host, right, :left)
    assert_same bottom, target(host, right, :down)
  end

  def test_arrows_skip_a_sigil_that_is_not_focusable_now
    a = Box.new(:a)
    off = Box.new(:off, focusable: false)
    b = Box.new(:b)
    host = Host.new { vertical { [a, off, b].each { |s| region(height: 1) { s } } } }
    mount(host)

    assert_same b, target(host, a, :down)
    assert_same a, target(host, b, :up)
  end

  def test_no_wrap_at_either_end
    form = Form.new
    mount(form)

    assert_nil target(form, form.cancel, :down)
    assert_nil target(form, form.save, :down)
    assert_nil target(form, form.name, :up)
  end

  def test_a_focus_order_inside_the_group_makes_it_linear_on_up_and_down
    form = Form.new
    form.order = [form.save, form.name, form.notify, form.beta, form.plan, form.cancel]
    mount(Thaum::Panel.new(child: form))

    assert_same form.name, target(form, form.save, :down)
    assert_equal form.order, walk(form, form.save, :down)
    assert_equal form.order.reverse, walk(form, form.cancel, :up)
    %i[left right].each do |direction|
      form.order.each { |s| assert_nil target(form, s, direction), "#{direction} from #{s.inspect}" }
    end
  end

  def test_a_linear_octagram_is_one_region_to_the_splits_around_it
    form = Form.new
    form.order = [form.save, form.name, form.notify, form.beta, form.plan, form.cancel]
    beside = Box.new(:beside)
    below = Box.new(:below)
    panel = Thaum::Panel.new(child: Host.new do
      vertical do
        region(height: 6) do
          horizontal do
            region(width: 20) { form }
            region(width: 20) { beside }
          end
        end
        region(height: 1) { below }
      end
    end)
    mount(panel)

    assert_same beside, target(panel, form.name, :right)
    assert_same form.save, target(panel, beside, :left)
    assert_same below, target(panel, form.cancel, :down)
    assert_same form.name, target(panel, form.save, :down)
    assert_same form.cancel, target(panel, below, :up)
  end

  # Defensive: ADR 0002 validation rejects a focus_order that lists a Sigil
  # that isn't focusable, so a mounted tree never holds this one. FocusMove
  # still steps over the entry rather than landing on it.
  def test_an_invalid_focus_order_listing_a_sigil_that_is_not_focusable_is_stepped_over
    form = Form.new
    disabled = Box.new(:disabled, focusable: false)
    form.order = [form.name, disabled, form.notify]
    group = Host.new { vertical { region(height: 6) { form } } }
    mount(group)

    assert_same form.notify, target(group, form.name, :down)
    assert_same form.name, target(group, form.notify, :up)
  end

  # A Sigil disabled while focused drops out of its Octagram's focus_order
  # (validation requires the order to cover exactly the focusable leaves).
  # Arrows from it follow that Octagram's partition instead.
  def test_from_a_sigil_that_left_its_octagrams_focus_order_arrows_follow_the_partition
    form = Form.new
    form.beta.focusable = false
    form.order = [form.save, form.name, form.notify, form.plan, form.cancel]
    panel = Thaum::Panel.new(child: form)
    mount(panel)

    assert_same form.plan, target(panel, form.beta, :down)
    assert_same form.notify, target(panel, form.beta, :up)
    assert_nil target(panel, form.beta, :right)
  end

  def test_a_linear_octagram_holding_the_focus_is_still_linear_from_its_listed_sigils
    form = Form.new
    form.beta.focusable = false
    form.order = [form.save, form.name, form.notify, form.plan, form.cancel]
    mount(Thaum::Panel.new(child: form))

    assert_same form.name, target(form, form.save, :down)
    assert_same form.plan, target(form, form.notify, :down)
  end

  def test_a_focus_order_outside_the_group_does_not_change_arrows
    form = Form.new
    panel = Thaum::Panel.new(child: form)
    app = mount(panel)
    app.order = [form.cancel, form.save, form.plan, form.beta, form.notify, form.name]

    assert_equal [form.name, form.notify, form.beta, form.plan, form.save], walk(panel, form.name, :down)
    assert_same form.cancel, target(panel, form.save, :right)
    assert_nil target(panel, form.name, :up)
  end

  def test_entering_a_vertical_stack_from_below_lands_on_its_last_region
    a, b, c, side, below = %i[a b c side below].map { |n| Box.new(n) }
    host = Host.new do
      vertical do
        region(height: 3) do
          horizontal do
            region(width: 10) { vertical { [a, b, c].each { |s| region(height: 1) { s } } } }
            region(width: 10) { side }
          end
        end
        region(height: 1) { below }
      end
    end
    mount(host)

    assert_same c, target(host, below, :up)
    assert_same a, target(host, side, :left)
    assert_same b, target(host, a, :down)
    assert_same below, target(host, c, :down)
  end

  def test_up_from_below_a_row_enters_the_row_at_its_first_region
    x, y, z = %i[x y z].map { |n| Box.new(n) }
    host = Host.new do
      vertical do
        region(height: 1) do
          horizontal do
            region(width: 10) { x }
            region(width: 10) { y }
          end
        end
        region(height: 1) { z }
      end
    end
    mount(host)

    assert_same x, target(host, z, :up)
    assert_same z, target(host, y, :down)
  end

  # A Codex's shape holds only the page it shows, so arrows never reach a
  # Sigil on a page that isn't shown.
  def test_a_codex_inside_the_group_offers_only_its_current_page
    above, on_first, on_second = %i[above on_first on_second].map { |n| Box.new(n) }
    codex = Class.new do
      include Thaum::Codex

      page(:first) { on_first }
      page(:second) { on_second }
    end.new
    host = Host.new do
      vertical do
        region(height: 1) { above }
        region(height: 3) { codex }
      end
    end
    mount(host)

    assert_same on_first, target(host, above, :down)
    assert_nil target(host, on_second, :up)
  end

  def test_a_nested_focus_group_is_walked_like_a_plain_octagram
    form = Form.new
    outer = Thaum::Panel.new(child: Thaum::Panel.new(child: form))
    mount(outer)

    assert_same form.save, target(outer, form.plan, :down)
  end

  def test_from_outside_the_group_answers_nil
    form = Form.new
    above = Box.new(:above)
    mount(Host.new do
      vertical do
        region(height: 1) { above }
        region(height: 6) { form }
      end
    end)

    assert_nil target(form, above, :down)
    assert_nil target(form, Box.new(:stray), :down)
  end

  def test_an_unknown_direction_raises
    form = Form.new
    mount(form)

    assert_raises(ArgumentError) { target(form, form.name, :sideways) }
  end
end
