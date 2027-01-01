# frozen_string_literal: true

module Thaum
  # Sigil's constants, kept out of Sigil: users include Sigil, so a constant
  # inside it would hide their own top-level constant of the same name
  # in every Sigil class. See test/test_mixin_constants.rb.
  module SigilInternals
    # Class-level declarations mixed into every Sigil.
    module ClassMethods
      # Declare attributes whose writer asks for a frame when the value
      # changes. Generates a public reader and a `name=` writer per name.
      # Value equality (`==`) gates the request: assigning an equal value is a
      # no-op. Intended for public attributes set off the input path (ticks,
      # Actions); internal-only state keeps a manual request_redraw.
      def redraws_on(*names)
        names.each do |name|
          attr_reader name

          ivar = :"@#{name}"
          define_method(:"#{name}=") do |value|
            return if value == instance_variable_get(ivar)

            instance_variable_set(ivar, value)
            request_redraw
          end
        end
      end
    end
  end
  private_constant :SigilInternals

  module Sigil
    include Concerns::Scheduling
    include Concerns::Delivery
    include Concerns::Summoner

    def self.included(base)
      base.extend(SigilInternals::ClassMethods)
      base.extend(Concerns::Mappings) if base.is_a?(Class)
    end

    attr_accessor :rect, :thaum_app, :thaum_mounted

    # The root of the tree this Sigil is laid out in (today always the App);
    # nil before it is wired and once it leaves the tree.
    attr_accessor :thaum_root

    # The innermost enclosing Octagram, or the App: where emit sends events.
    def thaum_handler_parent = @handler_parent

    def thaum_handler_parent=(parent)
      @handler_parent = parent
    end

    # The safe-nav `&.` makes `focused_sigil` nil when no app is set; nil.equal?(self) is false.
    def focused?    = @thaum_app&.focused_sigil.equal?(self)
    def focusable?  = true

    # True while this Sigil's layer (the App, or the open Overlay it is in)
    # holds the keyboard, focused or not. False with no App, out of a tree
    # (unmounted, or in an Overlay that ended), and in the toaster's tree.
    # An Overlay that takes the keyboard holds it before it blurs the
    # covered Sigil, so on_blur can tell a cover from a real leave:
    #
    #   def on_blur
    #     return unless in_keyboard_layer? # covered by an Overlay, not leaving
    #     validate
    #   end
    def in_keyboard_layer?
      root = thaum_root
      !!(@thaum_app && root && @thaum_app.thaum_keyboard_root.equal?(root))
    end

    def request_redraw = @thaum_app&.request_redraw

    def emit(event)
      app = @thaum_app or return
      if app.thaum_in_on_decree
        return app.thaum_defer_emit(self, event) if app.thaum_emit_waits?(self)

        raise Thaum::EmitFromDecreeError, "emit called from on_decree"
      end
      return if app.thaum_drop_emit?(self, event)

      (@handler_parent || app).thaum_dispatch_from_child(event)
    end

    # Rendering — override in subclass
    def render(canvas:, theme:); end

    # Terminal event handlers — defaults propagate via emit. The app repaints
    # after each of these events except a :move MouseEvent: an on_mouse that
    # changes state on :move must call request_redraw (or set a redraws_on
    # attribute).
    def on_key(event)   = emit(event)
    def on_mouse(event) = emit(event)
    def on_paste(event) = emit(event)

    # Events from an overlay this Sigil summoned arrive here; the default
    # passes them on up the chain.
    def on_event(event) = emit(event)

    # Framework-internal: an overlay this Sigil summoned passes an event on.
    def thaum_dispatch_from_child(event)
      Runtime::Dispatch.invoke_handler(target: self, event: event, label: "#{self.class}#on_event")
    end

    # Lifecycle — override for side effects
    def on_mount; end
    def on_unmount; end
    def on_focus; end
    def on_blur; end
    def on_decree(decree); end
    def on_tick(event); end

    # The pointer has moved off this Sigil: the next mouse event hit
    # something else, or nothing. Called by dispatch, never by the terminal.
    # A Sigil that routes mouse events to inner parts itself must forward it
    # to them.
    # Usually triggered by a :move, so it too must ask for a frame itself.
    def on_mouse_leave; end

    # True between a :press dispatched to this Sigil and its :release:
    # until then its :drag and :release events come here wherever the
    # pointer is, with x/y relative to this rect (possibly negative or past
    # its edges). False once the capture is cancelled: an overlay opened or
    # ended, this Sigil left the tree, or the release went missing.
    def mouse_captured? = @thaum_app&.thaum_mouse_capture.equal?(self) || false

    # Framework-internal: called on unmount, right after on_unmount and
    # thaum_cancel_timers, so pointer state (a held press, a hover) can't survive
    # to a remount even when on_unmount skips `super` or raises. Dispatch
    # forgets a detached Sigil instead of sending on_mouse_leave. Override
    # in a Sigil that tracks pointer state; the default does nothing.
    def reset_pointer_state; end
  end
end
