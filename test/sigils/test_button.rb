# frozen_string_literal: true

require "test_helper"

class TestButtonWidget < Minitest::Test
  def buffer = @buffer ||= Thaum::Rendering::Buffer.new(width: 10, height: 1)

  def canvas
    @canvas ||= Thaum::Rendering::Canvas.new(buffer: buffer,
                                             rect: Thaum::Rect.new(x: 0, y: 0, width: 10, height: 1))
  end

  def theme = @theme ||= Thaum::Themes[:catppuccin_mocha]

  # --- State ---

  def test_label_and_default_state
    b = Thaum::Button.new(label: "OK")
    assert_equal "OK", b.label
    refute b.disabled?
    assert b.focusable?
  end

  def test_disabled_button_is_not_focusable
    b = Thaum::Button.new(label: "OK", disabled: true)
    assert b.disabled?
    refute b.focusable?
  end

  # --- Activation ---

  def test_enter_emits_pressed_with_label
    b = Thaum::Button.new(label: "Save")
    emitted = []
    b.define_singleton_method(:emit) { |e| emitted << e }
    b.on_key(Thaum::KeyEvent.new(key: :enter))
    assert_equal 1, emitted.size
    assert_instance_of Thaum::Button::PressedEvent, emitted.first
    assert_equal "Save", emitted.first.label
  end

  def test_space_emits_pressed
    b = Thaum::Button.new(label: "OK")
    emitted = []
    b.define_singleton_method(:emit) { |e| emitted << e }
    b.on_key(Thaum::KeyEvent.new(key: " "))
    assert_instance_of Thaum::Button::PressedEvent, emitted.first
  end

  def test_modified_space_propagates_instead_of_pressing
    # Ctrl-Space and Alt-Space are distinct keys an app may bind; they must
    # not click the focused button.
    [{ ctrl: true }, { alt: true }].each do |mods|
      b = Thaum::Button.new(label: "OK")
      emitted = []
      b.define_singleton_method(:emit) { |e| emitted << e }
      event = Thaum::KeyEvent.new(key: " ", **mods)
      b.on_key(event)
      assert_equal [event], emitted, "#{mods} should propagate"
    end
  end

  def test_disabled_does_not_emit_on_enter
    b = Thaum::Button.new(label: "OK", disabled: true)
    emitted = []
    b.define_singleton_method(:emit) { |e| emitted << e }
    b.on_key(Thaum::KeyEvent.new(key: :enter))
    assert_empty emitted
  end

  def test_unhandled_key_propagates
    b = Thaum::Button.new(label: "OK")
    emitted = []
    b.define_singleton_method(:emit) { |e| emitted << e }
    evt = Thaum::KeyEvent.new(key: :f1)
    b.on_key(evt)
    assert_equal [evt], emitted
  end

  # --- Rendering ---

  def test_renders_label_centered
    b = Thaum::Button.new(label: "Hi")
    b.render(canvas: canvas, theme: theme)
    row = buffer.row_text(y: 0)
    assert_equal "Hi", row.strip
  end

  def test_renders_with_accent_fg_when_focused
    b = Thaum::Button.new(label: "Hi")
    b.define_singleton_method(:focused?) { true }
    b.render(canvas: canvas, theme: theme)
    assert_equal theme.accent, buffer.cell(x: 4, y: 0).style.fg
  end

  def test_renders_with_dim_fg_when_disabled
    b = Thaum::Button.new(label: "Hi", disabled: true)
    b.render(canvas: canvas, theme: theme)
    assert_equal theme.dim, buffer.cell(x: 4, y: 0).style.fg
  end

  def test_renders_with_hover_bg_when_focused
    b = Thaum::Button.new(label: "Hi")
    b.define_singleton_method(:focused?) { true }
    b.render(canvas: canvas, theme: theme)

    assert_equal theme.hover, buffer.cell(x: 4, y: 0).style.bg
  end

  def test_renders_with_no_bg_when_unfocused
    b = Thaum::Button.new(label: "Hi")
    b.define_singleton_method(:focused?) { false }
    b.render(canvas: canvas, theme: theme)
    assert_nil buffer.cell(x: 4, y: 0).style.bg
  end

  def test_keyboard_activation_with_enter
    b = Thaum::Button.new(label: "Save")
    emitted = []
    b.define_singleton_method(:emit) { |e| emitted << e }
    b.on_key(Thaum::KeyEvent.new(key: :enter))
    assert_equal 1, emitted.size
  end

  def test_keyboard_activation_with_space
    b = Thaum::Button.new(label: "Save")
    emitted = []
    b.define_singleton_method(:emit) { |e| emitted << e }
    b.on_key(Thaum::KeyEvent.new(key: " "))
    assert_equal 1, emitted.size
  end

  def test_disabled_does_not_activate_on_enter
    b = Thaum::Button.new(label: "OK", disabled: true)
    emitted = []
    b.define_singleton_method(:emit) { |e| emitted << e }
    b.on_key(Thaum::KeyEvent.new(key: :enter))
    assert_empty emitted
  end

  def test_disabled_does_not_activate_on_space
    b = Thaum::Button.new(label: "OK", disabled: true)
    emitted = []
    b.define_singleton_method(:emit) { |e| emitted << e }
    b.on_key(Thaum::KeyEvent.new(key: " "))
    assert_empty emitted
  end

  # --- Mouse ---

  def button(**)
    Thaum::Button.new(**).tap do |b|
      b.on_mount
      b.define_singleton_method(:emitted) { @emitted ||= [] }
      b.define_singleton_method(:emit) { |e| emitted << e }
      b.define_singleton_method(:renders) { @renders ||= 0 }
      b.define_singleton_method(:request_render) { @renders = renders + 1 }
    end
  end

  def mouse(action:, button: :left, x: 0, y: 0)
    Thaum::MouseEvent.new(action: action, button: button, abs_x: x, abs_y: y)
  end

  def test_move_sets_hovered
    b = button(label: "OK")
    b.on_mouse(mouse(action: :move, button: nil))

    assert_predicate b, :hovered?
    refute_predicate b, :pressed?
  end

  def test_drag_over_the_button_counts_as_hover
    b = button(label: "OK")
    b.on_mouse(mouse(action: :drag))

    assert_predicate b, :hovered?
  end

  # A captured drag keeps arriving after the pointer leaves the rect, with
  # x/y outside it.
  def test_drag_outside_the_rect_is_not_hover
    b = button(label: "OK")
    b.rect = Thaum::Rect.new(x: 0, y: 0, width: 10, height: 1)
    b.on_mouse(mouse(action: :drag, x: 12, y: 0))

    refute_predicate b, :hovered?
    b.on_mouse(mouse(action: :drag, x: 4, y: -1))

    refute_predicate b, :hovered?
  end

  def test_release_outside_the_rect_does_not_activate
    b = button(label: "OK")
    b.rect = Thaum::Rect.new(x: 0, y: 0, width: 10, height: 1)
    b.on_mouse(mouse(action: :press, x: 2, y: 0))
    b.on_mouse(mouse(action: :release, x: 12, y: 0))

    assert_empty b.emitted
    refute_predicate b, :pressed?
    refute_predicate b, :hovered?
  end

  def test_left_press_sets_pressed_and_hovered
    b = button(label: "OK")
    b.on_mouse(mouse(action: :press))

    assert_predicate b, :pressed?
    assert_predicate b, :hovered?
  end

  def test_left_release_after_press_activates
    b = button(label: "Save")
    b.on_mouse(mouse(action: :press))
    b.on_mouse(mouse(action: :release))

    assert_equal 1, b.emitted.size
    assert_instance_of Thaum::Button::PressedEvent, b.emitted.first
    assert_equal "Save", b.emitted.first.label
    refute_predicate b, :pressed?
  end

  def test_release_without_a_prior_press_does_not_activate
    b = button(label: "OK")
    b.on_mouse(mouse(action: :release))

    assert_empty b.emitted
  end

  def test_non_left_buttons_do_not_press
    b = button(label: "OK")
    b.on_mouse(mouse(action: :press, button: :right))

    refute_predicate b, :pressed?

    b.on_mouse(mouse(action: :release, button: :right))

    assert_empty b.emitted
  end

  def test_scroll_over_the_button_is_eaten
    b = button(label: "OK")
    b.on_mouse(mouse(action: :scroll, button: :wheel_up))

    assert_empty b.emitted, "a Button is a click target — it does not bubble mouse events"
    refute_predicate b, :pressed?
  end

  def test_disabled_button_ignores_mouse_entirely
    b = button(label: "OK", disabled: true)
    b.on_mouse(mouse(action: :move, button: nil))
    b.on_mouse(mouse(action: :press))
    b.on_mouse(mouse(action: :release))

    refute_predicate b, :hovered?
    refute_predicate b, :pressed?
    assert_empty b.emitted
  end

  def test_state_change_requests_a_render
    b = button(label: "OK")
    before = b.renders
    b.on_mouse(mouse(action: :move, button: nil))

    assert_equal before + 1, b.renders
  end

  def test_repeated_moves_do_not_request_more_renders
    b = button(label: "OK")
    b.on_mouse(mouse(action: :move, button: nil))
    before = b.renders
    3.times { b.on_mouse(mouse(action: :move, button: nil)) }

    assert_equal before, b.renders, "hover is already set — nothing changed"
  end

  # Dispatch calls on_mouse_leave once the pointer hits something else;
  # that is the only way a press dragged elsewhere ever clears.
  def test_mouse_leave_clears_hover_and_press
    b = button(label: "OK")
    b.on_mouse(mouse(action: :press))
    b.on_mouse_leave

    refute_predicate b, :pressed?
    refute_predicate b, :hovered?

    b.on_mouse(mouse(action: :release))

    assert_empty b.emitted, "the press left — its release must not activate"
  end

  def test_mouse_leave_on_an_idle_button_does_not_request_a_render
    b = button(label: "OK")
    before = b.renders
    b.on_mouse_leave

    assert_equal before, b.renders
  end

  # Silence is not a signal: a held, stationary press reports nothing until
  # its release, so Button keeps no timer that could expire it.
  def test_mounting_schedules_no_timer
    b = button(label: "OK")
    b.on_mouse(mouse(action: :press))
    b.thaum_advance_timers(10)

    assert_predicate b, :pressed?
  end

  # --- Mouse rendering ---

  def test_renders_hover_bg_when_hovered
    b = Thaum::Button.new(label: "Hi")
    b.on_mount
    b.on_mouse(mouse(action: :move, button: nil))
    b.render(canvas: canvas, theme: theme)

    assert_equal theme.hover, buffer.cell(x: 4, y: 0).style.bg
    assert_equal theme.accent, buffer.cell(x: 4, y: 0).style.fg
  end

  # A press sets both flags, so this also pins the precedence: pressed wins
  # over hovered in `colors`.
  def test_renders_pressed_bg_when_pressed_even_though_hover_is_also_set
    b = Thaum::Button.new(label: "Hi")
    b.on_mount
    b.on_mouse(mouse(action: :press))

    assert_predicate b, :hovered?

    b.render(canvas: canvas, theme: theme)

    refute_equal theme.hover, theme.pressed, "the two states must be visually distinct"
    assert_equal theme.pressed, buffer.cell(x: 4, y: 0).style.bg
  end

  def test_content_size_is_its_label
    assert_equal({ width: 4, height: 1 }, Thaum::Button.new(label: "Save").content_size(width: 80, height: 24))
  end

  def test_content_size_measures_a_label_as_it_is_drawn
    assert_equal({ width: 2, height: 1 }, Thaum::Button.new(label: 42).content_size(width: 80, height: 24))
    runs = [["Sa", Thaum::Rendering::Style.new(fg: :red)], ["ve", nil]]

    assert_equal({ width: 4, height: 1 }, Thaum::Button.new(label: runs).content_size(width: 80, height: 24))
  end
end
