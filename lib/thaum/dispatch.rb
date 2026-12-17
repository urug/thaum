# frozen_string_literal: true

module Thaum
  # Routes an event to the right handler.
  #
  # Two entry points share the same per-event-type case in {#invoke_handler}:
  #
  #   {.from_queue} — events popped off the main run-loop queue. Routes by
  #                   target (modal vs focused Sigil vs App) and returns
  #                   true when the caller should mark the app dirty.
  #   {.from_child} — bubbled events from a Sigil's emit. Routes to the
  #                   handler parent (next outer Octagram, or the App).
  module Dispatch
    module_function

    # Route one event popped off the main queue. Sets the dirty flag for
    # every routed event that does not opt out (TickEvent, a :move
    # MouseEvent and unknown objects do).
    def from_queue(app:, event:)
      if quit_shortcut?(event)
        app.quit
        return
      end
      if suspend_shortcut?(event)
        app.request_suspend
        return
      end

      modal = app.modal_sigil
      auto_dirty =
        case event
        when KeyEvent   then route_key(app: app, modal: modal, event: event)
        when PasteEvent then route_paste(app: app, modal: modal, event: event)
        when MouseEvent then route_mouse(app: app, modal: modal, event: event)
        when ResizeEvent
          Thaum.safe_invoke("App#on_resize") { app.on_resize(event) }
          true
        when TickEvent
          route_tick(app: app, modal: modal, event: event)
          false
        when Event
          Thaum.safe_invoke("App#on_event") { app.on_event(event) }
          true
        else
          false
        end

      app.request_render if auto_dirty
    end

    # Bubbled from a Sigil emit. Caller (App or Octagram) supplies its own
    # safe_invoke label so the stderr trace identifies the handler.
    def invoke_handler(target:, event:, label:)
      Thaum.safe_invoke(label) do
        case event
        when KeyEvent   then target.on_key(event)
        when MouseEvent then target.on_mouse(event)
        when PasteEvent then target.on_paste(event)
        else
          target.on_event(event) if event.is_a?(Event)
        end
      end
    end

    def quit_shortcut?(event)
      event.is_a?(KeyEvent) && event.ctrl? && event.key == "c"
    end

    # Raw mode turns off ISIG, so the terminal delivers Ctrl-Z as a byte
    # instead of sending SIGTSTP. Like Ctrl-C, it never reaches a handler.
    # Without job control (no TSTP, e.g. Windows) it is an ordinary key.
    def suspend_shortcut?(event)
      event.is_a?(KeyEvent) && event.ctrl? && event.key == "z" && Signal.list.key?("TSTP")
    end

    def route_key(app:, modal:, event:)
      return handle_modal_key(app: app, modal: modal, event: event) if modal

      if (focused = app.focused_sigil)
        Thaum.safe_invoke("#{focused.class}#on_key") { focused.on_key(event) }
      else
        Thaum.safe_invoke("App#handle_tab_cycle") { app.handle_tab_cycle(event) } if event.key == :tab
        Thaum.safe_invoke("App#on_key") { app.on_key(event) }
      end
      true
    end

    def handle_modal_key(app:, modal:, event:)
      # Plain Escape dismisses the modal — handler never sees it.
      if event.key == :escape && !event.ctrl? && !event.alt? && !event.shift?
        app.hide_modal
        return true
      end
      # Tab / Shift-Tab are eaten while a modal is active.
      return false if event.key == :tab

      Thaum.safe_invoke("#{modal.class}#on_key") { modal.on_key(event) }
      true
    end

    def route_paste(app:, modal:, event:)
      target =
        if modal
          modal
        elsif (focused = app.focused_sigil)
          focused
        else
          app
        end
      label = target.equal?(app) ? "App#on_paste" : "#{target.class}#on_paste"
      Thaum.safe_invoke(label) { target.on_paste(event) }
      true
    end

    def route_mouse(app:, modal:, event:)
      if modal
        rect = app.modal_rect
        inside = rect && HitTest.point_in_rect?(x: event.abs_x, y: event.abs_y, rect: rect)
        # Outside the rect the event is eaten, but the modal has still lost
        # the pointer — a press dragged out must not survive to a later
        # release inside.
        notify_mouse_leave(app: app, target: inside ? modal : nil)
        dispatch_modal_mouse(modal: modal, event: event, rect: rect) if inside
      else
        dispatch_mouse_event(app: app, event: event)
      end
      # One :move arrives per cell crossed, and most change nothing. A
      # handler that does change state on one requests its own render.
      event.action != :move
    end

    # The terminal never reports "the cursor left this rect", and the
    # :release of a press dragged elsewhere is routed to whatever is now
    # underneath. Only dispatch sees every mouse event, so it tells the
    # previous target when the pointer moves on: the next mouse event that
    # hits a different Sigil (or none) calls the old one's on_mouse_leave.
    def notify_mouse_leave(app:, target:)
      previous = app.mouse_target
      return if previous.equal?(target)

      app.mouse_target = target
      return unless previous.is_a?(Sigil) && mounted?(app: app, sigil: previous)

      Thaum.safe_invoke("#{previous.class}#on_mouse_leave") { previous.on_mouse_leave }
    end

    # The remembered target may have been repartitioned out (or its modal
    # hidden) since the last mouse event; both detach it (thaum_app and
    # handler_parent cleared), so it is forgotten rather than notified.
    # Walks only when the target changes, not per event.
    def mounted?(app:, sigil:)
      return true if sigil.equal?(app.modal_sigil)

      Tree.walk(app) { |node| return true if node.equal?(sigil) }
      false
    end

    # Each node's scheduled timers advance immediately before its on_tick,
    # driven by the framework rather than by a default on_tick body — so a
    # node that overrides on_tick without calling super keeps its timers.
    def route_tick(app:, modal:, event:)
      tick_node(app, event, label: "App")
      # A node repartitioned away mid-tick is skipped; one mounted mid-tick
      # waits for the next tick (the delta predates it).
      Tree.walk_mounted(app) do |node|
        next unless node.is_a?(Sigil) || node.is_a?(Octagram)

        tick_node(node, event, label: node.class)
      end
      # Modal Sigil ticks last, after the layout tree (per spec).
      tick_node(modal, event, label: modal.class) if modal
    end

    # advance_timers needs no safe_invoke — Timer wraps each callback
    # itself, so only a framework bug could raise here and that should not
    # be swallowed.
    def tick_node(node, event, label:)
      node.advance_timers(event.delta)
      Thaum.safe_invoke("#{label}#on_tick") { node.on_tick(event) }
    end

    # Hit-test by absolute coords, set canvas-relative x/y on the event, and
    # dispatch to the hit Sigil's on_mouse. If no Sigil is hit, dispatch to
    # the App's on_mouse with abs_x/abs_y unchanged. On :press, transfer
    # focus to the hit Sigil if focusable.
    def dispatch_mouse_event(app:, event:)
      hit = HitTest.hit(app: app, abs_x: event.abs_x, abs_y: event.abs_y)
      notify_mouse_leave(app: app, target: hit)
      if hit
        r = hit.rect
        localized = event.with(x: event.abs_x - r.x, y: event.abs_y - r.y)
        Thaum.safe_invoke("App#focus") { app.focus(hit) } if event.action == :press && hit.focusable?
        Thaum.safe_invoke("#{hit.class}#on_mouse") { hit.on_mouse(localized) }
      else
        Thaum.safe_invoke("App#on_mouse") { app.on_mouse(event) }
      end
    end

    # Route an in-rect MouseEvent to the modal Sigil, translating absolute
    # coords to rect-relative. The caller eats out-of-bounds events.
    def dispatch_modal_mouse(modal:, event:, rect:)
      local = event.with(x: event.abs_x - rect.x, y: event.abs_y - rect.y)
      Thaum.safe_invoke("#{modal.class}#on_mouse") { modal.on_mouse(local) }
    end
  end
end
