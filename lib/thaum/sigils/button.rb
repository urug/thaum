# frozen_string_literal: true

module Thaum
  # Clickable, focusable label. Activates on Enter/Space when focused, or on
  # a left click. Tracks hover and pressed state from mouse events, which
  # arrive only while the cursor is inside its rect (the dispatcher
  # hit-tests before calling on_mouse), and drops both on on_mouse_leave.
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

    def on_key(event)
      return emit(event) if event.ctrl? || event.alt? # Ctrl/Alt-Space are not activation

      case event.key
      when :enter, " " then activate
      else                  emit event
      end
    end

    # The cursor left this rect, possibly mid-press: the :release of a press
    # dragged elsewhere is routed to whatever is now underneath, so it will
    # never arrive here. Mouse silence is not a signal: a held, stationary
    # press reports nothing until its release.
    def on_mouse_leave = clear_transient_state

    # Unmounting (a hidden modal, a repartitioned-away leaf) detaches the
    # Button, so dispatch forgets it rather than sending on_mouse_leave. A
    # press held through the unmount must not survive to a later remount.
    def on_unmount = clear_transient_state

    # A Button is the floor of click routing: it consumes every mouse event
    # that hit-tests to it rather than bubbling the ones it ignores.
    def on_mouse(event)
      return if disabled?

      case event.action
      when :move, :drag then set_state(hovered: true)
      when :press       then press if event.button == :left
      when :release     then release if event.button == :left
      end
    end

    def render(canvas:, theme:)
      fg, bg = colors(theme)
      canvas.fill(bg: bg) if bg
      canvas.text(content: @label, fg: fg, bg: bg, align: :center)
    end

    private

    def press = set_state(hovered: true, pressed: true)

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
      request_render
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
