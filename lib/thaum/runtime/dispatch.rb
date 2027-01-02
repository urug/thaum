# frozen_string_literal: true

module Thaum
  module Runtime
    # Routes an event to the right handler. Two entry points:
    #
    #   {.from_queue}     — events popped off the main queue. Routes by
    #                       target (focused Sigil, keyboard layer, pointer
    #                       layer) and calls
    #                       app.request_redraw itself unless the event opts
    #                       out.
    #   {.invoke_handler} — events bubbled from a Sigil's emit, called by the
    #                       handler parent (App#thaum_dispatch_from_child or an
    #                       Octagram) with itself as the target.
    #
    # Keys and events go through the target's key_mapping / event_mapping
    # (thaum_deliver_key / thaum_deliver_event) and reach on_key / on_event
    # only when nothing is mapped.
    module Dispatch
      module_function

      # Route one event popped off the main queue. Asks for a frame
      # (request_redraw) for every routed event that does not opt out
      # (TickEvent, a :move MouseEvent and unknown objects do).
      def from_queue(app:, event:)
        if quit_shortcut?(event)
          app.quit
          return
        end
        if suspend_shortcut?(event)
          app.thaum_request_suspend
          return
        end

        auto_dirty =
          case event
          when KeyEvent   then route_key(app: app, event: event)
          when PasteEvent then route_paste(app: app, event: event)
          when MouseEvent then route_mouse(app: app, event: event)
          when ResizeEvent
            Thaum.safe_invoke("App#on_resize") { app.on_resize(event) }
            true
          when TickEvent
            route_tick(app: app, event: event)
            false
          when Event
            Thaum.safe_invoke("App#on_event") { app.thaum_deliver_event(event) }
            true
          else
            false
          end

        app.request_redraw if auto_dirty
      end

      # Bubbled from a Sigil emit. Caller (App or Octagram) supplies its own
      # safe_invoke label so the stderr trace identifies the handler.
      def invoke_handler(target:, event:, label:)
        Thaum.safe_invoke(label) do
          case event
          when KeyEvent   then target.thaum_deliver_key(event)
          when MouseEvent then target.on_mouse(event)
          when PasteEvent then target.on_paste(event)
          else
            target.thaum_deliver_event(event) if event.is_a?(Event)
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

      def route_key(app:, event:)
        if (focused = app.focused_sigil)
          Thaum.safe_invoke("#{focused.class}#on_key") { focused.thaum_deliver_key(event) }
        else
          # Nothing focused: the layer holding the keyboard gets the key.
          root = app.thaum_keyboard_root
          Thaum.safe_invoke("App#thaum_handle_tab_cycle") { app.thaum_handle_tab_cycle(event) } if event.key == :tab
          Thaum.safe_invoke("#{root_label(app, root)}#on_key") { root.thaum_deliver_key(event) }
        end
        true
      end

      def route_paste(app:, event:)
        target = app.focused_sigil || app.thaum_keyboard_root
        Thaum.safe_invoke("#{root_label(app, target)}#on_paste") { target.on_paste(event) }
        true
      end

      def root_label(app, target) = target.equal?(app) ? "App" : target.class.to_s

      # What App#thaum_mouse_capture holds after a capture is cancelled mid-drag (an
      # overlay opened, or the captor left the tree, its own overlay ending
      # included): the :drag and :release still to come belong to a gesture
      # nobody owns any more.
      SWALLOW = :swallow

      # Under any-motion tracking a :move reports that no button is held, and
      # a second :press that the first was released somewhere we never heard
      # about (another window, a lost focus). Either ends a held capture. A
      # second button pressed while the first is held (a chord) looks the
      # same and ends it too: the rest of that drag is routed by position.
      LOST_RELEASE = %i[press move].freeze
      CAPTURED     = %i[drag release].freeze

      # Backdrop press: values that let mouse events through to the layer
      # below (:dismiss_and_pass dismisses its overlay on a press first).
      PASSING = %i[pass dismiss_and_pass].freeze

      def route_mouse(app:, event:)
        cancel_capture(app: app, swallow: false) if app.thaum_mouse_capture && LOST_RELEASE.include?(event.action)

        if app.thaum_mouse_capture
          if CAPTURED.include?(event.action)
            route_captured(app: app, event: event)
          else
            dispatch_uncaptured(app: app, event: event)
          end
        else
          dispatch_mouse_event(app: app, event: event)
        end
        # One :move arrives per cell crossed, and most change nothing. A
        # handler that does change state on one asks for a frame itself.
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
      # mouse target until the release. The captor keeps the gesture
      # wherever the pointer goes, whichever layer is under it.
      def route_captured(app:, event:)
        captor = app.thaum_mouse_capture
        target = captured_target(app: app, captor: captor, event: event)
        # Cleared before the release is delivered, so a release handler that
        # summons an overlay or presses anything sees no capture to cancel.
        app.thaum_mouse_capture = nil if event.action == :release
        deliver(app: app, target: target, event: event) if target
      end

      # The captor, if it can still take this event, else nil. A Sigil
      # captor that leaves the tree is forgotten (SWALLOW); an overlay
      # captor that ends is not, so it is checked here.
      def captured_target(app:, captor:, event:)
        return if captor.equal?(SWALLOW)
        return app if captor.equal?(app)
        return unless attached?(app: app, sigil: captor)

        inside = HitTest.point_in_rect?(x: event.abs_x, y: event.abs_y, rect: captor.rect)
        notify_mouse_leave(app: app, target: inside ? captor : nil)
        # The leave handler may have removed the captor (forgotten), or
        # cancelled the capture: summoning an overlay does, even on a
        # release, since the capture is held until here.
        captor if app.thaum_mouse_capture.equal?(captor)
      end

      # Still laid out in this App. A cheap check, not a tree walk: anything
      # that leaves the tree is unmounted (thaum_mounted false, not the nil of
      # a never-mounted Sigil), and a detached one loses its App too.
      def attached?(app:, sigil:)
        !sigil.rect.nil? && sigil.thaum_mounted != false && sigil.thaum_app.equal?(app)
      end

      # The layer an uncaptured mouse event belongs to: from the top overlay
      # down, past each overlay whose backdrop at the point passes events
      # on, to the first that does not; the App if every overlay passes.
      # Also returns the overlays passed on the way, top first.
      def pointer_layer(app, event)
        passed = []
        app.thaum_overlays.reverse_each do |overlay|
          return [overlay, passed] unless PASSING.include?(backdrop_press(overlay, event))

          passed << overlay
        end
        [app, passed]
      end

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
      def dispatch_uncaptured(app:, event:)
        root, = pointer_layer(app, event)
        hit = HitTest.hit(app: root, abs_x: event.abs_x, abs_y: event.abs_y)
        deliver(app: app, target: hit || root, event: event) unless backdrop_press(root, event)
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

      # The remembered target may have been repartitioned out (or its
      # overlay ended) since the last mouse event; both detach it (thaum_app
      # and thaum_handler_parent cleared), so it is forgotten rather than
      # notified. Walks only when the target changes, not per event.
      def mounted?(app:, sigil:)
        Tree.walk(app) { |node| return true if node.equal?(sigil) }
        app.thaum_overlays.each { |overlay| Tree.walk(overlay) { |node| return true if node.equal?(sigil) } }
        false
      end

      # Each node's scheduled timers advance immediately before its on_tick,
      # driven by the framework rather than by a default on_tick body — so a
      # node that overrides on_tick without calling super keeps its timers.
      def route_tick(app:, event:)
        overlays = app.thaum_overlays
        tick_node(app, event, label: "App")
        # A node repartitioned away mid-tick is skipped; one mounted mid-tick
        # waits for the next tick (the delta predates it).
        Tree.walk_mounted(app) do |node|
          next unless node.is_a?(Sigil) || node.is_a?(Octagram)

          tick_node(node, event, label: node.class)
        end
        overlays.each { |overlay| tick_overlay(app, overlay, event) }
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
        node.thaum_advance_timers(event.delta, event.time)
        Thaum.safe_invoke("#{label}#on_tick") { node.on_tick(event) }
      end

      # Hit-test by absolute coords, set canvas-relative x/y on the event, and
      # dispatch to the hit Sigil's on_mouse. If no Sigil is hit, dispatch to
      # the App's on_mouse with abs_x/abs_y unchanged. On :press, transfer
      # focus to the hit Sigil if focusable, and capture the pointer for it
      # (or the App) until the release.
      def dispatch_mouse_event(app:, event:)
        root, passed = pointer_layer(app, event)
        dismissed = event.action == :press && passed.find { |o| backdrop_press(o, event) == :dismiss_and_pass }
        return dismiss_and_pass(app:, overlay: dismissed, event:) if dismissed

        hit = HitTest.hit(app: root, abs_x: event.abs_x, abs_y: event.abs_y)
        notify_mouse_leave(app: app, target: hit)
        # A leave handler that summoned or ended an overlay moved the
        # pointer to another layer: the gesture belongs to nobody.
        return capture_press(app:, event:, captor: SWALLOW) unless pointer_layer(app, event).first.equal?(root)

        backdrop = backdrop_press(root, event)
        return on_backdrop(app:, overlay: root, press: backdrop, event:) if backdrop

        Thaum.safe_invoke("App#focus") { app.focus(hit) } if hit && event.action == :press && hit.focusable?
        # Before on_mouse, so a press handler that summons an overlay cancels
        # it. A leave handler that repartitioned the hit Sigil away leaves
        # nothing to deliver to. A blur or focus handler above that summoned
        # or ended an overlay moved the pointer to another layer: the gesture
        # belongs to nobody.
        gone = (hit && !attached?(app: app, sigil: hit)) || !pointer_layer(app, event).first.equal?(root)
        capture_press(app: app, event: event, captor: gone ? SWALLOW : hit || root)
        deliver(app: app, target: hit || root, event: event) unless gone
      end

      # A press on a :dismiss_and_pass backdrop dismisses its overlay, then
      # is routed again as if it had just arrived. Only if the stack shrank:
      # a dismiss handler that summoned a replacement there would otherwise
      # take the press round again, so it goes nowhere instead.
      def dismiss_and_pass(app:, overlay:, event:)
        before = app.thaum_overlays.size
        Thaum.safe_invoke("#{overlay.class}#dismiss") { overlay.dismiss }
        return capture_press(app: app, event: event, captor: SWALLOW) unless app.thaum_overlays.size < before

        dispatch_mouse_event(app: app, event: event)
      end
    end
  end
end
