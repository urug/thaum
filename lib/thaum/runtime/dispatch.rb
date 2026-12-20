# frozen_string_literal: true

module Thaum
  module Runtime
    # Routes an event to the right handler. Two entry points:
    #
    #   {.from_queue}     — events popped off the main queue. Routes by
    #                       target (modal vs focused Sigil vs App) and calls
    #                       app.request_render itself unless the event opts
    #                       out.
    #   {.invoke_handler} — events bubbled from a Sigil's emit, called by the
    #                       handler parent (App#thaum_dispatch_from_child or an
    #                       Octagram) with itself as the target.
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
          app.thaum_request_suspend
          return
        end

        modal = app.thaum_modal_sigil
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
          # Nothing focused: the layer holding the keyboard gets the key.
          root = app.thaum_keyboard_root
          Thaum.safe_invoke("App#thaum_handle_tab_cycle") { app.thaum_handle_tab_cycle(event) } if event.key == :tab
          Thaum.safe_invoke("#{root_label(app, root)}#on_key") { root.on_key(event) }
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
            app.thaum_keyboard_root
          end
        Thaum.safe_invoke("#{root_label(app, target)}#on_paste") { target.on_paste(event) }
        true
      end

      def root_label(app, target) = target.equal?(app) ? "App" : target.class.to_s

      # What App#thaum_mouse_capture holds after a capture is cancelled mid-drag (a
      # modal opened or closed, the captor left the tree): the :drag and
      # :release still to come belong to a gesture nobody owns any more.
      SWALLOW = :swallow

      # Under any-motion tracking a :move reports that no button is held, and
      # a second :press that the first was released somewhere we never heard
      # about (another window, a lost focus). Either ends a held capture. A
      # second button pressed while the first is held (a chord) looks the
      # same and ends it too: the rest of that drag is routed by position.
      LOST_RELEASE = %i[press move].freeze
      CAPTURED     = %i[drag release].freeze

      def route_mouse(app:, modal:, event:)
        if app.thaum_mouse_capture && LOST_RELEASE.include?(event.action)
          cancel_capture(app: app, swallow: false)
          modal = app.thaum_modal_sigil # the leave handler may have opened one
        end

        if app.thaum_mouse_capture
          if CAPTURED.include?(event.action)
            route_captured(app: app, event: event)
          else
            dispatch_uncaptured(app: app, modal: modal, event: event)
          end
        elsif modal
          route_modal_mouse(app: app, modal: modal, event: event)
        else
          dispatch_mouse_event(app: app, event: event)
        end
        # One :move arrives per cell crossed, and most change nothing. A
        # handler that does change state on one requests its own render.
        event.action != :move
      end

      # End a held capture without a release. The captor hears
      # on_mouse_leave unless it already has since the pointer left it. With
      # swallow, the rest of the gesture's :drag and :release go nowhere.
      def cancel_capture(app:, swallow:)
        captor = app.thaum_mouse_capture or return

        app.thaum_mouse_capture = swallow ? SWALLOW : nil
        notify_mouse_leave(app: app, target: nil) if captor.is_a?(Sigil) && app.thaum_mouse_target.equal?(captor)
      end

      # Lifecycle hook: a captor leaving the tree is forgotten, not notified
      # (reset_pointer_state covers it), and the rest of its drag goes nowhere.
      def forget_captor(sigil)
        app = sigil.thaum_app
        app.thaum_mouse_capture = SWALLOW if app&.thaum_mouse_capture.equal?(sigil)
      end

      # A :drag or :release of a captured press. Coordinates are relative to
      # the captor's current rect and may fall outside it; on_mouse_leave
      # still fires when the pointer crosses out, so state a Sigil drops on
      # leave (Button's press) stays dropped, but no other Sigil becomes the
      # mouse target until the release.
      def route_captured(app:, event:)
        captor = app.thaum_mouse_capture
        # Cleared first, so a release handler that opens a modal or presses
        # anything sees no capture to cancel.
        app.thaum_mouse_capture = nil if event.action == :release
        return if captor.equal?(SWALLOW)
        return deliver(app: app, target: app, event: event) if captor.equal?(app)

        return swallow_rest(app: app, captor: captor) unless owns_pointer?(app: app, sigil: captor)

        inside = HitTest.point_in_rect?(x: event.abs_x, y: event.abs_y, rect: captor.rect)
        notify_mouse_leave(app: app, target: inside ? captor : nil)
        # The leave handler may have hidden the captor, covered it with a
        # modal, or cancelled the capture.
        held = event.action == :release || app.thaum_mouse_capture.equal?(captor)
        return swallow_rest(app: app, captor: captor) unless held && owns_pointer?(app: app, sigil: captor)

        deliver(app: app, target: captor, event: event)
      end

      # The captor can't take the rest of its drag any more. forget_captor
      # and the modal code normally got here first; this is the backstop.
      def swallow_rest(app:, captor:)
        app.thaum_mouse_capture = SWALLOW if app.thaum_mouse_capture.equal?(captor)
      end

      # Still laid out in this App. A cheap check, not a tree walk: anything
      # that leaves the tree is unmounted (thaum_mounted false, not the nil of
      # a never-mounted Sigil), and a detached one loses its App too.
      def attached?(app:, sigil:)
        !sigil.rect.nil? && sigil.thaum_mounted != false && sigil.thaum_app.equal?(app)
      end

      # Attached, and not under a modal it isn't. No check for a layer above
      # is needed: opening an overlay ends any held press.
      def owns_pointer?(app:, sigil:)
        modal = app.thaum_modal_sigil
        attached?(app: app, sigil: sigil) && (modal.nil? || modal.equal?(sigil))
      end

      # The layer the pointer belongs to: the top overlay, or the App. Every
      # overlay takes the whole screen's mouse for now; backdrop(press:
      # :pass) is what will let events through to the layer below.
      def pointer_root(app) = app.thaum_overlays.last || app

      # The press: of the backdrop under the event, nil when there is none.
      # Regions never overlap, so a backdrop never lies under a Sigil.
      def backdrop_press(root, event)
        return unless root.is_a?(Overlay)

        root.thaum_backdrop_press_at(x: event.abs_x, y: event.abs_y)
      end

      # Every mouse event over a backdrop is eaten, and so is the rest of a
      # gesture pressed there. A press on a press: :dismiss backdrop also
      # dismisses the overlay.
      def on_backdrop(app:, overlay:, press:, event:)
        capture_press(app: app, event: event, captor: SWALLOW)
        return unless press == :dismiss && event.action == :press

        Thaum.safe_invoke("#{overlay.class}#dismiss") { overlay.dismiss }
      end

      # A :scroll while a press is captured goes to whatever is under the
      # pointer, like any wheel, but leaves the hover bookkeeping to the captor.
      def dispatch_uncaptured(app:, modal:, event:)
        x = event.abs_x
        y = event.abs_y
        if modal
          rect = app.thaum_modal_rect
          deliver(app: app, target: modal, event: event) if rect && HitTest.point_in_rect?(x: x, y: y, rect: rect)
        else
          root = pointer_root(app)
          hit = HitTest.hit(app: root, abs_x: x, abs_y: y)
          deliver(app: app, target: hit || root, event: event) unless backdrop_press(root, event)
        end
      end

      def route_modal_mouse(app:, modal:, event:)
        rect = app.thaum_modal_rect
        inside = rect && HitTest.point_in_rect?(x: event.abs_x, y: event.abs_y, rect: rect)
        # Outside the rect the event is eaten, but the modal has still lost
        # the pointer — a press dragged out must not survive to a later
        # release inside.
        notify_mouse_leave(app: app, target: inside ? modal : nil)
        # The previous target's leave handler may have hidden or replaced it.
        inside &&= owns_pointer?(app: app, sigil: modal)
        capture_press(app: app, event: event, captor: inside ? modal : SWALLOW)
        deliver(app: app, target: modal, event: event) if inside
      end

      def capture_press(app:, event:, captor:)
        app.thaum_mouse_capture = captor if event.action == :press
      end

      # On a Sigil, with x/y relative to its rect; on the App, as is.
      def deliver(app:, target:, event:)
        if target.equal?(app)
          Thaum.safe_invoke("App#on_mouse") { app.on_mouse(event) }
        else
          r = target.rect
          local = event.with(x: event.abs_x - r.x, y: event.abs_y - r.y)
          Thaum.safe_invoke("#{target.class}#on_mouse") { target.on_mouse(local) }
        end
      end

      # The terminal never reports "the cursor left this rect", and the
      # :release of a press dragged elsewhere is routed to whatever is now
      # underneath. Only dispatch sees every mouse event, so it tells the
      # previous target when the pointer moves on: the next mouse event that
      # hits a different Sigil (or none) calls the old one's on_mouse_leave.
      def notify_mouse_leave(app:, target:)
        previous = app.thaum_mouse_target
        return if previous.equal?(target)

        app.thaum_mouse_target = target
        return unless previous.is_a?(Sigil) && mounted?(app: app, sigil: previous)

        Thaum.safe_invoke("#{previous.class}#on_mouse_leave") { previous.on_mouse_leave }
      end

      # The remembered target may have been repartitioned out (or its modal
      # hidden) since the last mouse event; both detach it (thaum_app and
      # thaum_handler_parent cleared), so it is forgotten rather than notified.
      # Walks only when the target changes, not per event.
      def mounted?(app:, sigil:)
        return true if sigil.equal?(app.thaum_modal_sigil)

        Tree.walk(app) { |node| return true if node.equal?(sigil) }
        app.thaum_overlays.each { |overlay| Tree.walk(overlay) { |node| return true if node.equal?(sigil) } }
        false
      end

      # Each node's scheduled timers advance immediately before its on_tick,
      # driven by the framework rather than by a default on_tick body — so a
      # node that overrides on_tick without calling super keeps its timers.
      def route_tick(app:, modal:, event:)
        overlays = app.thaum_overlays.dup
        tick_node(app, event, label: "App")
        # A node repartitioned away mid-tick is skipped; one mounted mid-tick
        # waits for the next tick (the delta predates it).
        Tree.walk_mounted(app) do |node|
          next unless node.is_a?(Sigil) || node.is_a?(Octagram)

          tick_node(node, event, label: node.class)
        end
        overlays.each { |overlay| tick_overlay(app, overlay, event) }
        # Modal Sigil ticks last, after the layout tree (per spec).
        tick_node(modal, event, label: modal.class) if modal
      end

      # Bottom overlay first, the overlay before its nodes. One that ended
      # earlier in this tick is skipped, and one that ends partway through
      # its own walk stops it; one summoned this tick waits for the next.
      # The App counts repartitions inside an overlay, so the App's
      # generation tells the walk the overlay's tree changed.
      def tick_overlay(app, overlay, event)
        return unless app.thaum_overlays.include?(overlay)

        tick_node(overlay, event, label: overlay.class)
        Tree.walk_mounted(overlay, generation_of: app) do |node|
          break unless app.thaum_overlays.include?(overlay)
          next unless node.is_a?(Sigil) || node.is_a?(Octagram)

          tick_node(node, event, label: node.class)
        end
      end

      # thaum_advance_timers needs no safe_invoke — Timer wraps each callback
      # itself, so only a framework bug could raise here and that should not
      # be swallowed.
      def tick_node(node, event, label:)
        node.thaum_advance_timers(event.delta)
        Thaum.safe_invoke("#{label}#on_tick") { node.on_tick(event) }
      end

      # Hit-test by absolute coords, set canvas-relative x/y on the event, and
      # dispatch to the hit Sigil's on_mouse. If no Sigil is hit, dispatch to
      # the App's on_mouse with abs_x/abs_y unchanged. On :press, transfer
      # focus to the hit Sigil if focusable, and capture the pointer for it
      # (or the App) until the release.
      def dispatch_mouse_event(app:, event:)
        root = pointer_root(app)
        hit = HitTest.hit(app: root, abs_x: event.abs_x, abs_y: event.abs_y)
        notify_mouse_leave(app: app, target: hit)
        backdrop = backdrop_press(root, event)
        return on_backdrop(app:, overlay: root, press: backdrop, event:) if backdrop

        Thaum.safe_invoke("App#focus") { app.focus(hit) } if hit && event.action == :press && hit.focusable?
        # Before on_mouse, so a press handler that opens a modal cancels it.
        # A leave, blur or focus handler above may already have opened one,
        # covering the hit Sigil: then the gesture belongs to nobody.
        # A leave handler that repartitioned the hit Sigil away leaves nothing
        # to deliver to. One that summoned or ended an overlay moved the
        # pointer to another layer: the event belongs to nobody.
        gone = (hit && !attached?(app: app, sigil: hit)) || !pointer_root(app).equal?(root)
        capture_press(app: app, event: event, captor: app.thaum_modal_sigil || gone ? SWALLOW : hit || root)
        deliver(app: app, target: hit || root, event: event) unless gone
      end
    end
  end
end
