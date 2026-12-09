# frozen_string_literal: true

module Thaum
  # Clickable, focusable label. Activates on Enter/Space when focused, or on
  # a left click. Tracks hover and pressed state from mouse events, which
  # arrive only while the cursor is inside its rect (the dispatcher
  # hit-tests before calling on_mouse).
  class Button
    include Sigil

    PressedEvent = Thaum::Event.define(:label)

    # How long a window of mouse silence has to be before transient state is
    # dropped. Checked on its own timer — see #on_mount.
    STALE_AFTER = 0.2

    attr_reader :label

    def initialize(label:, disabled: false)
      @label      = label
      @disabled   = disabled
      @hovered    = false
      @pressed    = false
      @mouse_seen = false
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

    # Two things go unreported by the terminal: "the cursor left this rect",
    # and the :release of a press that was dragged elsewhere (the hit-test
    # routes release to whatever rect is now under the cursor). Both look
    # identical from here — mouse events simply stop arriving — so both are
    # recovered by dropping the transient state after a full quiet window.
    def on_mount
      every(STALE_AFTER) do
        @mouse_seen ? @mouse_seen = false : clear_transient_state
      end
    end

    # A Button is the floor of click routing: it consumes every mouse event
    # that hit-tests to it rather than bubbling the ones it ignores.
    def on_mouse(event)
      return if disabled?

      @mouse_seen = true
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
