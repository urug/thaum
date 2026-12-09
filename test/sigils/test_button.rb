# frozen_string_literal: true

require "test_helper"

class TestButtonWidget < Minitest::Test
  def buffer = @buffer ||= Thaum::Rendering::Buffer.new(width: 10, height: 1)

  def canvas
    @canvas ||= Thaum::Rendering::Canvas.new(buffer: buffer,
                                             rect: Thaum::Rect.new(x: 0, y: 0, width: 10, height: 1))
  end

  def theme = @theme ||= Thaum::Themes::DEFAULT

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

  # The hit-test routes :release to whatever rect is under the cursor, so a
  # press-then-drag-away never delivers :release to the original button.
  # Nothing reports "the cursor left" either. Both recover the same way.
  def test_state_clears_when_mouse_events_stop
    b = button(label: "OK")
    b.on_mouse(mouse(action: :press))

    assert_predicate b, :pressed?

    b.advance_timers(Thaum::Button::STALE_AFTER) # window in which we did see events
    b.advance_timers(Thaum::Button::STALE_AFTER) # a whole window with none

    refute_predicate b, :pressed?
    refute_predicate b, :hovered?
  end

  def test_state_survives_while_mouse_events_keep_arriving
    b = button(label: "OK")
    b.on_mouse(mouse(action: :press))

    4.times do
      b.advance_timers(Thaum::Button::STALE_AFTER)
      b.on_mouse(mouse(action: :move, button: nil))
    end

    assert_predicate b, :pressed?
  end

  def test_idle_button_does_not_request_renders
    b = button(label: "OK")
    before = b.renders
    5.times { b.advance_timers(Thaum::Button::STALE_AFTER) }

    assert_equal before, b.renders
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
end
