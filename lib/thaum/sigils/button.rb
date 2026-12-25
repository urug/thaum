# frozen_string_literal: true

module Thaum
  # Clickable, focusable label. Activates on Enter/Space when focused, or on
  # a left click. Tracks hover and pressed state from mouse events, and
  # drops both on on_mouse_leave. A press dragged off the button keeps
  # sending it :drag and :release (pointer capture), with x/y outside its
  # rect: those are neither hover nor a click.
  class Button
    include Sigil

    PressedEvent = Thaum::Event.define(:label)

    attr_reader :label

    def initialize(label:, disabled: false)
      @label      = label
      @disabled   = disabled
      @hovered    = false
      @pressed    = false
    end

    def disabled?  = @disabled
    def focusable? = !@disabled
    def hovered?   = @hovered
    def pressed?   = @pressed

    # One row as wide as its label. See region(width: :content).
    def content_size(**) = { width: Rendering::TextLayout.width(@label), height: 1 }

    def on_key(event)
      return emit(event) if event.ctrl? || event.alt? # Ctrl/Alt-Space are not activation

      case event.key
      when :enter, " " then activate
      else                  emit event
      end
    end

    # The cursor left this rect, possibly mid-press. Dragging back in does
    # not re-arm the press. Mouse silence is not a signal: a held,
    # stationary press reports nothing until its release.
    def on_mouse_leave = clear_transient_state

    # A press held through an unmount (an ended overlay, a repartitioned-away
    # leaf) must not survive to fire after a remount.
    def reset_pointer_state = clear_transient_state

    # A Button is the floor of click routing: it consumes every mouse event
    # that hit-tests to it rather than bubbling the ones it ignores.
    def on_mouse(event)
      return if disabled?

      return clear_transient_state unless inside?(event)

      case event.action
      when :move, :drag then set_state(hovered: true)
      when :press       then press if event.button == :left
      when :release     then release if event.button == :left
      end
    end

    def render(canvas:, theme:)
      fg, bg = colors(theme)
      canvas.fill(fg: fg, bg: bg, highlight: true) if bg
      canvas.text(content: @label, fg: fg, bg: bg, align: :center)
    end

    private

    def press = set_state(hovered: true, pressed: true)

    # Without a rect (never laid out) every event counts as inside.
    def inside?(event)
      r = rect or return true
      event.x.between?(0, r.width - 1) && event.y.between?(0, r.height - 1)
    end

    # Only a release that follows a press *on this button* activates it.
    def release
      was_pressed = @pressed
      set_state(hovered: true, pressed: false)
      activate if was_pressed
    end

    def clear_transient_state = set_state(hovered: false, pressed: false)

    # Repaint only on an actual change — mouse motion arrives at terminal
    # speed and must not dirty a frame per event.
    def set_state(hovered: @hovered, pressed: @pressed)
      return if hovered == @hovered && pressed == @pressed

      @hovered = hovered
      @pressed = pressed
      request_redraw
    end

    def colors(theme)
      return [theme.dim, nil]              if disabled?
      return [theme.accent, theme.pressed] if @pressed
      return [theme.accent, theme.hover]   if @hovered || focused?

      [theme.fg, nil]
    end

    def activate
      return if disabled?

      emit PressedEvent.new(label: @label)
    end
  end
end
