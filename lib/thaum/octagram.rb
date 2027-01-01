# frozen_string_literal: true

module Thaum
  # A Member that packages other Members (Sigils and Octagrams) into one
  # object, so they can go where one Member is expected (a Panel's child, a
  # Codex page) or be reused. It has a layout, and may add behavior or
  # chrome (handlers, a `render` background, timers, lifecycle hooks), but
  # grouping alone is enough. Sits between its children and the App in the
  # dispatch chain: when a focused child Sigil emits, the innermost
  # enclosing Octagram's handler runs first, and propagates upward only if
  # it calls emit. See GLOSSARY.md.
  module Octagram
    include Layout
    include Concerns::Scheduling
    include Concerns::Delivery
    include Concerns::Summoner
    include Concerns::LayerMember

    # Classes only: Overlay and Codex, which include Octagram, extend their
    # own includers in their own `included`.
    def self.included(base)
      base.extend(Concerns::Mappings) if base.is_a?(Class)
    end

    attr_accessor :thaum_app, :thaum_mounted

    # The Sigil last focused inside this Octagram while it is a focus group;
    # nil before any, and on a group built anew. Ignored, not cleared, when
    # that Sigil leaves the tree: a Codex page turned back to brings the same
    # Sigil back, and it counts again. App#thaum_group_entry checks it is
    # still inside the group and can take focus on every read.
    attr_accessor :thaum_remembered_focus

    # The next outer Octagram, or the App: where emit sends events.
    def thaum_handler_parent = @handler_parent

    def thaum_handler_parent=(parent)
      @handler_parent = parent
    end

    # Where focus goes when a repartition removes the focused Sigil from
    # inside this Octagram (see ADR 0003): return one of its own focusable
    # Sigils, or nil to defer to the enclosing Octagram. Returning a Sigil
    # outside it, or one that isn't focusable, raises FocusOrderError from
    # the repartition, after focus has gone to the next Sigil in Tab order. A
    # Codex claim comes first. Defaults to the Sigil Tab lands on entering
    # this Octagram (its first unit, by the layer's focus_order); nil when
    # nothing inside is focusable. Tab entry itself doesn't use it.
    def initial_focus
      thaum_edge_leaf(direction: :next, order: (thaum_root || self).thaum_effective_focus_order)
    end

    # True when this Octagram is a focus group, declared with the class
    # macro `focus_group`. False for a class that includes Octagram through
    # its own module without forwarding the class macros (see Mappings).
    def focus_group? = self.class.respond_to?(:focus_group?) && self.class.focus_group?

    # Optional background — drawn before the Octagram's child sigils.
    # Override to paint a frame, border, or fill behind the children.
    def render(canvas:, theme:); end

    # Override to inset the rect the Octagram's children partition into,
    # so the render hook above is not overwritten by child rendering.
    # Return a Hash with any of :top, :bottom, :left, :right keys (each
    # an Integer; missing keys default to 0). For a 1-cell border on all
    # sides, return { top: 1, bottom: 1, left: 1, right: 1 }.
    def partition_inset = nil

    # Moves focus from the focused Sigil in `direction` (:up, :down, :left
    # or :right) the way an arrow key does, and returns true if it moved.
    # Starts in this Octagram if it is a focus group, else in the nearest
    # focus group around it; when that group can't move that way, tries
    # each enclosing group outward, up to the layer root. The groups nested
    # inside this Octagram are walked as if they were plain Octagrams, so it
    # moves inside a nested group, even the one holding the focused Sigil,
    # when there is room. false when focus is not inside this Octagram, or
    # no group can move it. Raises ArgumentError for any other direction.
    def move_focus(direction)
      FocusMove.validate_direction!(direction)
      app = @thaum_app or return false
      app.thaum_move_focus(direction, within: self)
    end

    # Handlers — same shape as Sigil. Defaults propagate to the handler
    # parent (the next outer Octagram, or the App). A focus group's on_key
    # first moves focus on a plain arrow (no Ctrl, Alt or Shift), within this
    # group only; an arrow it can't move with goes on to the handler parent,
    # so an enclosing group or the App can use it. A focus group that
    # overrides on_key calls super for the keys it doesn't handle, or loses
    # arrow movement.
    def on_key(event)
      return if focus_group? && FocusMove.arrow?(event) && thaum_step_focus(event.key)

      emit(event)
    end

    def on_mouse(event) = emit(event)
    def on_paste(event) = emit(event)
    def on_event(event) = emit(event)

    # Lifecycle — overridable.
    def on_mount; end
    def on_unmount; end

    # Focus — overridable (ADR 0014). This Octagram contains focus while the
    # focused Sigil is inside it. on_focus_enter runs when that starts,
    # on_focus_leave when it stops: focus moving out, an Overlay that takes
    # the keyboard covering this Octagram's layer (in_keyboard_layer? is
    # false there), or this Octagram leaving the tree while it contains
    # focus (a repartition, its Overlay ending, its Codex page turned away).
    # Nothing runs for a move inside it. One change runs the old Sigil's
    # on_blur, then on_focus_leave inner to outer, then on_focus_enter outer
    # to inner, then the new Sigil's on_focus; focused_sigil answers the new
    # Sigil throughout. A focus, summon, overlay end or repartition asked for
    # here waits as one asked for from on_blur does (see App#focus).
    def on_focus_enter; end
    def on_focus_leave; end
    def on_decree(decree); end
    def on_tick(event); end

    # Propagate an event to this Octagram's handler parent. Mirrors
    # Sigil#emit: drops framework-internal events and respects the
    # emit-from-on_decree guard.
    def emit(event)
      app = @thaum_app or return
      if app.thaum_in_on_decree
        return app.thaum_defer_emit(self, event) if app.thaum_emit_waits?(self)

        raise Thaum::EmitFromDecreeError, "emit called from on_decree"
      end
      return if app.thaum_drop_emit?(self, event)

      (@handler_parent || app).thaum_dispatch_from_child(event)
    end

    # Framework-internal: moves focus one arrow-step in `direction` within
    # this focus group, never past it; true if focus moved, or waits to
    # move (asked for from a focus hook, see App#focus).
    def thaum_step_focus(direction)
      app = @thaum_app or return false
      from = app.focused_sigil or return false
      target = FocusMove.target(group: self, from:, direction:) or return false

      app.focus(target)
      app.focused_sigil.equal?(target) || app.thaum_focus_waiting?(target)
    end

    # Called by a child Sigil (or nested Octagram) when it emits.
    def thaum_dispatch_from_child(event)
      Runtime::Dispatch.invoke_handler(target: self, event: event, label: "#{self.class}##{handler_name_for(event)}")
    end

    private

    def handler_name_for(event)
      case event
      when KeyEvent   then "on_key"
      when MouseEvent then "on_mouse"
      when PasteEvent then "on_paste"
      else                 "on_event"
      end
    end
  end
end
