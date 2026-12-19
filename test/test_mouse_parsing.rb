# frozen_string_literal: true

require "test_helper"

class TestMouseParsing < Minitest::Test
  def parse(bytes)
    Thaum::Input::Parser.parse(bytes)
  end

  # SGR mouse: ESC [ < Cb ; Cx ; Cy (M|m)
  # Cx/Cy are 1-based; we store 0-based on the event.

  def test_left_button_press
    events = parse("\e[<0;10;5M")
    assert_equal 1, events.size
    ev = events.first
    assert_instance_of Thaum::MouseEvent, ev
    assert_equal :left, ev.button
    assert_equal :press, ev.action
    assert_equal 9, ev.abs_x
    assert_equal 4, ev.abs_y
    refute ev.shift?
    refute ev.alt?
    refute ev.ctrl?
  end

  def test_left_button_release
    ev = parse("\e[<0;10;5m").first
    assert_equal :left, ev.button
    assert_equal :release, ev.action
  end

  def test_middle_button_press
    ev = parse("\e[<1;3;3M").first
    assert_equal :middle, ev.button
    assert_equal :press, ev.action
  end

  def test_right_button_press
    ev = parse("\e[<2;3;3M").first
    assert_equal :right, ev.button
    assert_equal :press, ev.action
  end

  def test_wheel_up_scroll
    ev = parse("\e[<64;5;5M").first
    assert_equal :wheel_up, ev.button
    assert_equal :scroll, ev.action
  end

  def test_wheel_down_scroll
    ev = parse("\e[<65;5;5M").first
    assert_equal :wheel_down, ev.button
    assert_equal :scroll, ev.action
  end

  # 66 and 67 are horizontal scroll: a sideways swipe in iTerm2, kitty,
  # WezTerm and Ghostty. They must not read as wheel_down.
  def test_wheel_left_scroll
    ev = parse("\e[<66;5;5M").first
    assert_equal :wheel_left, ev.button
    assert_equal :scroll, ev.action
  end

  def test_wheel_right_scroll
    ev = parse("\e[<67;5;5M").first
    assert_equal :wheel_right, ev.button
    assert_equal :scroll, ev.action
  end

  def test_wheel_keeps_modifiers
    # 64 | 4 (shift) | 16 (ctrl) | 2 (left)
    ev = parse("\e[<86;5;5M").first
    assert_equal :wheel_left, ev.button
    assert ev.shift?
    assert ev.ctrl?
  end

  # Bit 128 marks the extra buttons 8-11 (back, forward and so on). Their
  # low bits must not be read as left/middle/right, so the whole sequence
  # is consumed and dropped.
  def test_extra_buttons_are_dropped
    %w[128 129 130 131].each do |cb|
      assert_empty parse("\e[<#{cb};5;5M"), "press #{cb}"
      assert_empty parse("\e[<#{cb};5;5m"), "release #{cb}"
    end
  end

  def test_extra_button_drag_is_dropped
    assert_empty parse("\e[<160;5;5M") # 128 | 32 (motion)
  end

  def test_extra_button_with_modifiers_is_dropped
    assert_empty parse("\e[<148;5;5M") # 128 | 4 (shift) | 16 (ctrl)
  end

  def test_extra_button_drops_without_eating_neighbours
    events = parse("a\e[<128;5;5Mb")
    assert_equal(%w[a b], events.map(&:key))
  end

  def test_motion_without_button_is_a_move
    # Cb = 35 = 32 (motion) | 3 (no button). Under any-event tracking
    # (1003) this is a plain hover — the cursor moved with nothing held.
    ev = parse("\e[<35;7;8M").first

    assert_equal :move, ev.action
    assert_nil ev.button
    assert_equal 6, ev.abs_x
    assert_equal 7, ev.abs_y
  end

  def test_drag_with_left_button
    # Cb = 32 (motion) | 0 (left)
    ev = parse("\e[<32;7;8M").first
    assert_equal :drag, ev.action
    assert_equal :left, ev.button
  end

  def test_drag_with_right_button
    # Cb = 32 (motion) | 2 (right)
    ev = parse("\e[<34;7;8M").first
    assert_equal :drag, ev.action
    assert_equal :right, ev.button
  end

  def test_shift_modifier
    ev = parse("\e[<4;1;1M").first
    assert ev.shift?
    refute ev.alt?
    refute ev.ctrl?
    assert_equal :left, ev.button
  end

  def test_alt_modifier
    ev = parse("\e[<8;1;1M").first
    assert ev.alt?
    refute ev.shift?
    refute ev.ctrl?
  end

  def test_ctrl_modifier
    ev = parse("\e[<16;1;1M").first
    assert ev.ctrl?
    refute ev.shift?
    refute ev.alt?
  end

  def test_all_modifiers_combined
    # Cb = 0 | 4 | 8 | 16 = 28 (left + shift + alt + ctrl)
    ev = parse("\e[<28;2;2M").first
    assert_equal :left, ev.button
    assert ev.shift?
    assert ev.alt?
    assert ev.ctrl?
  end

  def test_multi_event_sequence
    events = parse("\e[<0;1;1M\e[<0;1;1m")
    assert_equal 2, events.size
    assert_equal :press, events[0].action
    assert_equal :release, events[1].action
  end

  def test_mouse_event_mixed_with_keys
    events = parse("a\e[<0;3;3Mb")
    assert_equal 3, events.size
    assert_instance_of Thaum::KeyEvent, events[0]
    assert_instance_of Thaum::MouseEvent, events[1]
    assert_instance_of Thaum::KeyEvent, events[2]
    assert_equal "a", events[0].key
    assert_equal "b", events[2].key
  end

  def test_coordinates_are_zero_based
    # SGR 1;1 corresponds to abs 0,0
    ev = parse("\e[<0;1;1M").first
    assert_equal 0, ev.abs_x
    assert_equal 0, ev.abs_y
  end

  def test_default_canvas_relative_coords_equal_absolute
    # Before dispatcher localizes, x/y default to abs_x/abs_y.
    ev = parse("\e[<0;10;5M").first
    assert_equal ev.abs_x, ev.x
    assert_equal ev.abs_y, ev.y
  end
end
