# frozen_string_literal: true

module Thaum
  module Concerns
    # Included by App.
    #
    # The overlays open above the App's tree, bottom first. Each is a root
    # of its own: laid out at the screen rect, wired with itself as root,
    # and painted after the App and every overlay below it.
    module OverlayStack
      # Framework-internal: the open overlays, bottom first.
      def thaum_overlays = @thaum_overlays || []

      # Framework-internal: the always-on-top roots (the toaster), above
      # every overlay, in the order they opened.
      def thaum_top_roots = @thaum_top_roots || []

      # Framework-internal: every layer above the App's tree, bottom first:
      # the overlays, then the always-on-top roots. An overlay summoned
      # later goes on the end of thaum_overlays, so it opens below them.
      def thaum_layers = thaum_overlays + thaum_top_roots

      # Framework-internal: the App's toaster, opened at startup.
      def thaum_toaster = @thaum_toaster

      # Framework-internal: open the toaster. Called once, at startup.
      def thaum_open_toaster = (@thaum_toaster = thaum_open_top_root(Toaster.new))

      # Framework-internal: lay out `root` at the screen rect, wire its tree
      # with itself as root, mount it and put it above every overlay for
      # good. It is never summoned or ended, never takes the keyboard, and
      # no cascade reaches it. Events it passes on bubble to the App.
      def thaum_open_top_root(root)
        root.thaum_app            = self
        root.thaum_handler_parent = self
        root.thaum_run_partition(rect: thaum_screen_rect)
        (@thaum_top_roots ||= []) << root
        root.thaum_wire_handler_parents(handler_parent: root, app: self, root: root)
        thaum_mount_layer(root)
        root
      end

      # Framework-internal: the layer holding the keyboard, the topmost
      # overlay that took focus, or else the App.
      def thaum_keyboard_root = thaum_focus_layers.last || self

      # Summon `overlay` above everything open so far and return it. The
      # block, if given, receives an OverlayOutcomes to register what runs
      # when the overlay ends:
      #
      #   summon(ConfirmOverlay.new("Delete?")) do |on|
      #     on.conclude { |yes| delete_file if yes }
      #     on.dismiss  { status("Cancelled") }
      #   end
      #
      # The overlay ends by calling its own conclude(value) or dismiss.
      # Summoning an overlay that is already open does nothing.
      #
      # Called while the App is busy (inside the on_blur, on_mount, on_focus
      # or on_unmount of another stack change, inside the on_blur or
      # on_focus of a focus change, during a repartition, during a decree
      # delivery, or during the App's first mount), the change waits its turn and runs once
      # the App has settled, so summon can return before the overlay is
      # open. The block still runs now.
      #
      # An overlay whose partition raises, or whose focus_order is invalid,
      # does not open. Summon raises the error when it opens the overlay at
      # once; a summon that waited logs it, or, at startup, raises it.
      #
      # Once the App is shutting down (from its own on_unmount on), summon
      # opens nothing: it warns and returns the overlay without running the
      # block, since nothing would draw the overlay or end it. The same holds
      # for a summon from a render (any node's, while the App paints), which
      # would otherwise open one overlay per frame.
      def summon(overlay, &) = thaum_summon(overlay, opener: self, &)

      # Framework-internal: summon with `opener` as the node the overlay's
      # events bubble to (Concerns::Summoner#summon passes itself).
      def thaum_summon(overlay, opener:)
        if thaum_shutting_down?
          Thaum.warn_internal("#{overlay.class} was not opened: the app is shutting down", level: :warn)
          return overlay
        end
        if thaum_painting?
          thaum_refuse_from_render("#{overlay.class} was not opened")
          return overlay
        end

        outcomes = OverlayOutcomes.new
        Thaum.safe_invoke("#{overlay.class} summon block") { yield outcomes } if block_given?
        thaum_stack_change("#{overlay.class} summon") { thaum_open_summoned(overlay, opener, outcomes) }
        overlay
      end

      # Framework-internal: the App's first mount (App#on_mount and the
      # mount walk) runs in the block. Stack changes made during it wait
      # until every node has mounted, then run before initial focus is
      # seeded, so the App's initial Sigil is not focused only to be blurred.
      def thaum_first_mount
        @thaum_first_mount = true
        yield
      ensure
        @thaum_first_mount = false
      end

      # Framework-internal: run the stack changes that waited for the first
      # mount. One that raises raises out of startup, as an invalid
      # focus_order in the App's own tree does.
      def thaum_after_first_mount
        @thaum_stack_queue_raises = true
        thaum_run_stack_queue
      ensure
        @thaum_stack_queue_raises = false
      end

      # Framework-internal: whether the App is still starting up: its first
      # mount, or the stack changes that waited for it.
      def thaum_starting? = !!(@thaum_first_mount || @thaum_stack_queue_raises)

      # Framework-internal: end `overlay` as :conclude (with `value`) or
      # :dismiss, now or, while the App is busy, once it has settled.
      def thaum_end_overlay(overlay, kind, value = nil)
        thaum_stack_change("#{overlay.class} #{kind}") { thaum_end_overlay_now(overlay, kind, value) }
        nil
      end

      private

      # Run `change` now if the App is settled, or else queue it. Queued
      # changes run in order once the App settles; each checks the stack
      # again when it runs. `label` names it in the log if it raises then.
      def thaum_stack_change(label, &change)
        return change.call unless thaum_stack_busy?

        (@thaum_stack_queue ||= []) << [label, change]
        thaum_after_decree(:thaum_stack_queue) { thaum_run_stack_queue } if @in_on_decree
        nil
      end

      def thaum_stack_busy?
        @thaum_stack_depth.to_i.positive? || @repartitioning || @in_on_decree || @thaum_first_mount ||
          @thaum_changing_focus || @thaum_holding_stack
      end

      # A queued change's error is its own: logged, not raised out of the
      # unrelated call that happens to drain the queue, and the changes
      # after it still run. During the startup drain (and the drains nested
      # in it) an error raises instead.
      def thaum_run_stack_queue
        until thaum_stack_busy? || @thaum_stack_queue.nil? || @thaum_stack_queue.empty?
          label, change = @thaum_stack_queue.shift
          next change.call if @thaum_stack_queue_raises

          Thaum.safe_invoke("#{label} (queued)", &change)
        end
      end

      # Mount `root`, then its Sigils and Octagrams. One that an on_mount
      # earlier in the pass removed is skipped, as the App's first mount
      # skips it, so it mounts when a later partition adds it back.
      def thaum_mount_layer(root)
        nodes = [root]
        Tree.walk(root) { |n| nodes << n if n.is_a?(Sigil) || n.is_a?(Octagram) }
        thaum_awaiting_mount(nodes) do
          thaum_mount_node(root)
          Tree.walk_mounted(root, generation_of: self) do |n|
            thaum_mount_node(n) if n.is_a?(Sigil) || n.is_a?(Octagram)
          end
        end
      end

      # Mark the App busy with a stack change for the block.
      def thaum_changing_stack
        @thaum_stack_depth = @thaum_stack_depth.to_i + 1
        yield
      ensure
        @thaum_stack_depth -= 1
      end

      # An opener that left its tree before a queued summon ran (one
      # summoning from its own on_unmount) opens nothing. A failed open
      # leaves nothing behind.
      def thaum_open_summoned(overlay, opener, outcomes)
        return if thaum_overlay_open?(overlay)

        unless thaum_opener_attached?(opener)
          Thaum.warn_internal("#{overlay.class} was not opened: its opener #{opener.class} left the tree",
                              level: :warn)
          return
        end

        thaum_overlay_outcomes[overlay] = outcomes
        thaum_overlay_openers[overlay] = opener
        begin
          thaum_changing_stack { thaum_open_overlay(overlay, opener: opener) }
        rescue StandardError
          thaum_overlay_outcomes.delete(overlay)
          thaum_overlay_openers.delete(overlay)
          raise
        end
        thaum_run_stack_queue
      end

      # The open step of a summon: lay out `overlay` at the screen rect,
      # wire its tree with itself as root, mount it and put it on top of the
      # stack. Events it passes on bubble to `opener`. An overlay that takes
      # focus becomes the keyboard layer: the Sigil that had the keyboard is
      # blurred first, and once its Sigils are mounted the overlay's
      # initial_focus is focused, unless its on_mount focused one.
      def thaum_open_overlay(overlay, opener:)
        overlay.thaum_app            = self
        overlay.thaum_handler_parent = opener
        begin
          overlay.thaum_run_partition(rect: thaum_screen_rect)
          # An invalid focus_order raises here, before anything has changed.
          overlay.thaum_validate_focus_order_tree
        rescue StandardError
          # It never opened, so it can't summon or emit as if it had.
          overlay.thaum_app            = nil
          overlay.thaum_handler_parent = nil
          raise
        end
        # A press held below is over: the rest of its gesture goes nowhere.
        Runtime::Dispatch.cancel_capture(app: self, swallow: true)
        takes_keyboard = Thaum.safe_invoke("#{overlay.class}#takes_keyboard?") { overlay.takes_keyboard? }
        if takes_keyboard
          # The overlay holds the keyboard before the covered Sigil's
          # on_blur runs, so a focus from there is remembered for the
          # covered layer rather than taken at once. One into the overlay
          # is remembered for the overlay (see thaum_opening_focus).
          covered = thaum_keyboard_root
          thaum_focus_layers << overlay
          thaum_opening(overlay) { thaum_cover_keyboard_layer(covered) }
        end
        (@thaum_overlays ||= []) << overlay
        overlay.thaum_wire_handler_parents(handler_parent: overlay, app: self, root: overlay)
        Panel::JoinCheck.validate(overlay)

        requests = thaum_focus_requests
        thaum_mount_layer(overlay)
        if takes_keyboard
          # A focus asked for during the mount pass (the overlay's own
          # on_mount, or a Sigil's) is later than the cover's and replaces
          # it, even one that leaves nothing focused. One that focused
          # something stands, as the App's does.
          thaum_layer_focus.delete(overlay) unless thaum_focus_requests == requests
          thaum_take_keyboard(overlay) if @focused_sigil.nil?
        end
        request_redraw
        overlay
      end

      # The App, or a node whose root is the App, an open overlay or a top
      # root. An overlay is its own root, so one that has ended is checked by
      # whether it is still open.
      def thaum_opener_attached?(opener)
        return true if opener.equal?(self)

        root = opener.thaum_root
        return false unless root

        root.equal?(self) || thaum_overlay_open?(root) || thaum_top_roots.any? { |r| r.equal?(root) }
      end

      # The overlay leaves the stack and unmounts (after the cascade), then
      # its handler runs, then whatever was queued meanwhile, then, if it
      # held the keyboard and nothing has taken it since, the layer below
      # gets it back. Ending an overlay that is not open, or is already
      # ending, does nothing.
      def thaum_end_overlay_now(overlay, kind, value)
        return unless thaum_overlay_open?(overlay)

        outcomes = thaum_overlay_outcomes.delete(overlay)
        held = thaum_changing_stack { thaum_remove_overlay(overlay) }
        handler = outcomes&.thaum_handler(kind)
        if handler
          Thaum.safe_invoke("#{overlay.class} #{kind} handler") do
            kind == :conclude ? handler.call(value) : handler.call
          end
        end
        thaum_run_stack_queue
        # A layer that is itself ending (this overlay was dismissed by its
        # opener's cascade) does not get the keyboard only to lose it again.
        root = thaum_keyboard_root
        thaum_take_keyboard(root) if held && @focused_sigil.nil? && !thaum_ending_overlays.key?(root)
      end

      # `overlay` is opening for the block: it holds the keyboard, but its
      # tree is neither wired nor mounted.
      def thaum_opening(overlay)
        was = @thaum_opening_overlay
        @thaum_opening_overlay = overlay
        yield
      ensure
        @thaum_opening_overlay = was
      end

      # While an overlay opens, its Sigils are not wired to it (no
      # thaum_root yet), so focus can't find their layer. A focus asked for
      # then (from the covered Sigil's on_blur, or a covered Octagram's
      # on_focus_leave) and aimed at one of them is remembered for the
      # overlay, and thaum_take_keyboard focuses it once the overlay has
      # mounted, in place of its initial_focus. Returns whether it was.
      def thaum_opening_focus(sigil)
        overlay = @thaum_opening_overlay
        return false unless overlay && sigil.focusable? &&
                            (overlay.thaum_leaf_sigils || []).any? { |leaf| leaf.equal?(sigil) }

        thaum_layer_focus[overlay] = sigil
        true
      end

      # Open, and not already on its way out.
      def thaum_overlay_open?(overlay)
        thaum_overlays.any? { |o| o.equal?(overlay) } && !thaum_ending_overlays.key?(overlay)
      end

      # Take `overlay` off the stack and unmount it, after dismissing every
      # overlay summoned from it, newest first. Returns whether it held the
      # keyboard; the caller decides when the layer below gets it back.
      # While this runs the overlay counts as ended, so ending it again
      # from its own on_blur or on_unmount, or from a handler the cascade
      # runs, does nothing.
      def thaum_remove_overlay(overlay)
        thaum_ending_overlays[overlay] = true
        thaum_overlays.reverse.each do |other|
          thaum_end_overlay_now(other, :dismiss, nil) if thaum_summoned_or_anchored_in?(other, overlay)
        end
        thaum_overlay_openers.delete(overlay)
        held = thaum_keyboard_root.equal?(overlay)
        thaum_release_keyboard if held
        @thaum_overlays.delete_if { |o| o.equal?(overlay) }
        thaum_focus_layers.delete_if { |o| o.equal?(overlay) }
        thaum_layer_focus.delete(overlay)
        thaum_detach_overlay(overlay)
        request_redraw
        held
      ensure
        thaum_ending_overlays.delete(overlay)
      end

      # Dismiss, newest first, every overlay whose opener or anchor a
      # repartition removed from the tree (a detached node has no root),
      # then lay out again, bottom first, every overlay whose anchor moved.
      # Runs once a repartition and everything queued during it have
      # finished, so handlers see a settled tree; laying an overlay out
      # again is a repartition, so an overlay anchored in it follows in
      # turn. An opener or anchor inside an overlay that ends is handled by
      # that overlay's cascade instead.
      def thaum_repartitions_settled
        thaum_overlays.reverse.each do |overlay|
          thaum_end_overlay(overlay, :dismiss) if thaum_left_behind?(overlay)
        end
        thaum_overlays.dup.each do |overlay|
          next unless thaum_overlay_open?(overlay) && overlay.thaum_anchor_moved?

          overlay.repartition(rect: thaum_screen_rect)
        end
        thaum_run_stack_queue
      end

      # Whether the node `overlay` was summoned from, or an anchor it was
      # placed next to, has left its tree.
      def thaum_left_behind?(overlay)
        opener = thaum_overlay_openers[overlay]
        (opener && opener.thaum_root.nil?) || overlay.thaum_anchor_gone?
      end

      # Whether `other` was summoned from `overlay`'s tree, or placed next to
      # a node in it.
      def thaum_summoned_or_anchored_in?(other, overlay)
        thaum_overlay_openers[other]&.thaum_root.equal?(overlay) ||
          other.thaum_anchor_nodes.any? { |node| node.thaum_root.equal?(overlay) }
      end

      # The node each open overlay was summoned from, by overlay.
      def thaum_overlay_openers = (@thaum_overlay_openers ||= {}.compare_by_identity)

      # The OverlayOutcomes registered by summon, by overlay.
      def thaum_overlay_outcomes = (@thaum_overlay_outcomes ||= {}.compare_by_identity)

      # Overlays being taken off the stack right now.
      def thaum_ending_overlays = (@thaum_ending_overlays ||= {}.compare_by_identity)

      # Overlays that took focus, bottom first. The last holds the keyboard.
      def thaum_focus_layers = (@thaum_focus_layers ||= [])

      # The Sigil each covered layer had focused, for when it gets the
      # keyboard back. focus on a Sigil in a covered layer records it here.
      def thaum_layer_focus = (@thaum_layer_focus ||= {}.compare_by_identity)

      # Blur the Sigil holding the keyboard and remember it for its layer;
      # the Octagrams around it hear on_focus_leave with the overlay already
      # holding the keyboard.
      # With nothing focused (the keyboard is between layers, as when a
      # conclude handler summons the next overlay) the layer keeps what it
      # already remembers.
      def thaum_cover_keyboard_layer(layer)
        covered = @focused_sigil
        return unless covered

        thaum_layer_focus[layer] = covered
        @focused_sigil = nil
        Thaum.safe_invoke("#{covered.class}#on_blur") { blur(covered) }
        contain_focus([])
      end

      # Blur the keyboard layer's focused Sigil before its layer ends, and
      # the Octagrams around it (the ending overlay included) hear
      # on_focus_leave while the layer still holds the keyboard.
      def thaum_release_keyboard
        lost = @focused_sigil
        @focused_sigil = nil
        Thaum.safe_invoke("#{lost.class}#on_blur") { blur(lost) } if lost
        contain_focus([])
      end

      # Focus `root`'s remembered Sigil if it can still take focus, or
      # else its initial_focus.
      def thaum_take_keyboard(root)
        remembered = thaum_layer_focus.delete(root)
        target = remembered if remembered && focusable_and_mounted?(remembered)
        target ||= Thaum.safe_invoke("#{root.class}#initial_focus") { root.initial_focus }
        focus(target) if target
      end

      # Unmount and detach the overlay's Sigils, then its Octagrams inner
      # before outer, then the overlay itself.
      def thaum_detach_overlay(overlay)
        leaves    = []
        octagrams = []
        Tree.walk(overlay) do |node|
          leaves << node if node.is_a?(Sigil)
          octagrams << node if node.is_a?(Octagram)
        end
        (leaves + octagrams.reverse + [overlay]).each { |node| Lifecycle.detach(node) }
      end

      # After the App, bottom overlay first. Taken once the App's pass has
      # settled, so an overlay that pass dismissed (its opener left) is not
      # laid out again.
      def thaum_repartition_overlays
        thaum_layers.each { |layer| layer.repartition(rect: thaum_screen_rect) }
      end

      def thaum_screen_rect = @screen_rect || @rect || Rect.new(x: 0, y: 0, width: 0, height: 0)
    end
  end
end
