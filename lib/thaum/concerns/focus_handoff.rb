# frozen_string_literal: true

module Thaum
  module Concerns
    # Included by App.
    module FocusHandoff
      # --- Focus ---

      # Asked for from inside the on_blur, on_focus, on_focus_leave or
      # on_focus_enter of a focus change in progress, the change waits until
      # every hook of that change has run, then runs as a change of its own;
      # the last one asked for wins. A repartition, summon or overlay end
      # asked for there waits too. What waited runs once the hooks have:
      # repartitions first, then the waiting focus and stack changes in the
      # order they were asked for.
      # The waiting focus is checked only when it runs, so it can name a
      # Sigil the repartition or summon adds. So on_focus and on_blur
      # alternate: no Sigil is blurred before it was focused, or gets
      # on_focus once another Sigil holds focus. Inside a repartition pass,
      # as from a focus repair, the repartitions and stack changes wait for
      # the pass, and a waiting focus asked for after any of them waits
      # with them (see thaum_after_repartitions).
      def focus(sigil)
        @thaum_focus_requests = thaum_focus_requests + 1
        # Focus repair's own focus is not a request (see thaum_keyboard_requests).
        counted = !@thaum_repairing_focus
        @thaum_repairing_focus = false
        # A Sigil in a layer that does not hold the keyboard is focused when
        # its layer gets the keyboard back, even from a hook.
        return thaum_layer_focus[sigil.thaum_root] = sigil if sigil && in_covered_layer?(sigil)
        # A Sigil in an overlay that is still opening is focused once it
        # has mounted and taken the keyboard.
        return if sigil && thaum_opening_focus(sigil)

        # Before the no-op check, so asking again for the Sigil being focused
        # replaces an earlier request. Notes the stack change queued last,
        # to run it after the stack changes asked for before it.
        if @thaum_changing_focus
          count_keyboard_request if counted
          return @thaum_waiting_focus = [sigil, thaum_last_stack_change]
        end
        return if sigil && !focusable_and_mounted?(sigil)
        # Its layer is ending: it would be detached holding the keyboard.
        return if sigil && thaum_ending_overlays.key?(sigil.thaum_root)

        count_keyboard_request if counted
        return if @focused_sigil.equal?(sigil)

        queued_before = thaum_last_stack_change
        begin
          change_focus(sigil)
        ensure
          # Even when a hook error escapes, so what it asked for doesn't run
          # with some later, unrelated change.
          run_what_waited(queued_before)
        end
      end

      # Framework-internal: the run loop's first focus, once every node has
      # mounted. Skips focus's mount check, since the mount pass has run, but
      # is otherwise a change like any other: the Octagrams around `sigil`
      # hear on_focus_enter before its on_focus, and a focus asked for from
      # either waits for them.
      def thaum_seed_focus(sigil)
        queued_before = thaum_last_stack_change
        begin
          change_focus(sigil)
        ensure
          run_what_waited(queued_before)
        end
      end

      # Framework-internal: how many times focus has been asked for, so a
      # caller can tell whether a hook asked in between.
      def thaum_focus_requests = @thaum_focus_requests.to_i

      # Framework-internal: how many focus requests were for the keyboard
      # layer: ones that took the waiting slot, or passed focus's checks (a
      # focus(nil) included). Not one remembered for a covered or opening
      # layer, one dropped at the checks, or focus repair's own.
      def thaum_keyboard_requests = @thaum_keyboard_requests.to_i

      # Framework-internal: whether `sigil` is the focus waiting for the
      # focus change in progress (see focus).
      def thaum_focus_waiting?(sigil)
        [@thaum_waiting_focus, @thaum_focus_after_pass].any? { |waiting| waiting&.first.equal?(sigil) }
      end

      # Framework-internal: called right after `sigil` mounts. Fires the
      # on_focus_enter and on_focus that focus deferred, if the Sigil is
      # still focused.
      def thaum_focus_after_mount(sigil)
        return unless @focus_awaiting_mount.equal?(sigil)

        @focus_awaiting_mount = nil
        return unless @focused_sigil.equal?(sigil)

        # The rest of the change that waited, with the same waiting: a focus
        # asked for from these hooks runs once they have.
        queued_before = thaum_last_stack_change
        finished = false
        begin
          @thaum_changing_focus = true
          contain_focus
          Thaum.safe_invoke("#{sigil.class}#on_focus") { sigil.on_focus } if @focused_sigil.equal?(sigil)
          finished = true
        ensure
          @thaum_changing_focus = false
          # As in change_focus: an escaping hook error drops what it asked for.
          @thaum_waiting_focus = nil unless finished
          run_what_waited(queued_before)
        end
      end

      def focus_next
        leaves = thaum_keyboard_root.thaum_effective_focus_order
        return if leaves.empty?

        idx = @focused_sigil ? (leaves.index(@focused_sigil) || -1) : -1
        focus(leaves[(idx + 1) % leaves.size])
      end

      def focus_prev
        leaves = thaum_keyboard_root.thaum_effective_focus_order
        return if leaves.empty?

        idx = @focused_sigil ? (leaves.index(@focused_sigil) || 0) : 0
        focus(leaves[(idx - 1) % leaves.size])
      end

      def focused_sigil = @focused_sigil

      # Moves focus from the focused Sigil in `direction` (:up, :down, :left
      # or :right) the way an arrow key does, and returns true if it moved:
      # tries the innermost focus group around the focused Sigil, then each
      # enclosing group outward, up to its layer root. false when nothing is
      # focused or no group can move it. Raises ArgumentError for any other
      # direction. Map a key to a method that calls it to remap arrows
      # (`key_mapping "j" => :focus_down`).
      def move_focus(direction)
        FocusMove.validate_direction!(direction)
        thaum_move_focus(direction)
      end

      # Framework-internal, for move_focus here and on an Octagram: the
      # focus groups around the focused Sigil, innermost first and bounded
      # at its layer root (an Overlay's handler parent is its opener, in
      # another layer). With `within`, starts at that Octagram, and moves
      # nothing when the focused Sigil is not inside it.
      def thaum_move_focus(direction, within: nil)
        sigil = @focused_sigil or return false
        return false unless sigil.thaum_root

        chain = enclosing_octagrams(sigil, root: sigil.thaum_root)
        # The layer root (an Overlay) isn't in the chain; from there, use it all.
        if within && !within.equal?(sigil.thaum_root)
          start = chain.index { |octagram| octagram.equal?(within) } or return false
          chain = chain.drop(start)
        end
        chain.select(&:focus_group?).any? { |group| group.thaum_step_focus(direction) }
      end

      # Layout#repartition repairs focus in two steps so a removed Sigil is
      # blurred before its on_unmount, and a newly added successor is focused
      # only after it is wired and mounted.
      #
      # Step 1, before the removed Sigils and Octagrams unmount: if the
      # focused Sigil was removed, blur it. Then each removed Octagram that
      # contains focus hears on_focus_leave, inner to outer. The Octagrams
      # that stay keep containing focus until step 2 says where it went, so
      # one that focus repair keeps focus inside runs nothing. Returns the
      # removed focused Sigil, for step 2 to replace; nil when focus was
      # not removed, or when one of these hooks asked for a focus in the
      # keyboard layer. That on_blur and on_focus_leave hold nothing back:
      # the focus they ask for runs at once, and as the last request it wins
      # over the repair's choice, even a focus(nil). One dropped at focus's
      # checks, or only remembered for another layer, leaves the repair to
      # run as if nothing was asked.
      def thaum_release_focus(removed:, removed_octagrams: [])
        requests = thaum_keyboard_requests
        lost = @focused_sigil
        lost = nil unless lost && removed.include?(lost)
        if lost
          @focused_sigil = nil
          Thaum.safe_invoke("#{lost.class}#on_blur") { blur(lost) }
          request_redraw
        end
        staying = thaum_focus_containers.reject { |octagram| removed_octagrams.include?(octagram) }
        contain_focus(staying) unless staying.size == thaum_focus_containers.size
        lost if thaum_keyboard_requests == requests
      end

      # Before a repartition of `root`'s tree: the Octagrams enclosing each
      # Sigil focus repair may need to replace (the focused Sigil, and the
      # Sigil `root`'s layer remembers while covered), innermost first,
      # stopping below the layer root. Captured before the removed Sigils
      # are detached, which clears their handler parents. Keyed by identity.
      def thaum_enclosing_octagrams(root:)
        [@focused_sigil, thaum_layer_focus[root]].compact.to_h do |sigil|
          [sigil, enclosing_octagrams(sigil, root:)]
        end.compare_by_identity
      end

      # Step 2, after the new Sigils mount: focus, in order of preference,
      # - the Sigil a node in the tree claims with thaum_claim_focus(lost)
      #   (a Codex whose page was turned);
      # - the Sigil built under lost's key, when the node that keyed lost
      #   forgot it and its pass built a focusable one again (ADR 0010);
      # - when no Sigil of `order_before` survived and the new order has the
      #   same shape (every Sigil rebuilt, as on a resize), the Sigil in
      #   lost's slot;
      # - the initial_focus of the innermost Octagram that enclosed `lost`
      #   (from `enclosing`, see thaum_enclosing_octagrams) and is still in
      #   the tree, the same object, trying each enclosing Octagram outward
      #   until one names a focusable, mounted Sigil (ADR 0003);
      # - the next surviving Sigil after `lost` in `order_before` (the
      #   thaum_effective_focus_order captured before repartition), wrapping;
      #   else the first focusable in the new order;
      # - else nothing.
      # `root` is the tree the repartition ran in (the App, or an overlay):
      # every candidate comes from that tree only. A covered layer's
      # remembered focus (see Concerns::OverlayStack) is repaired the same
      # way, without callbacks. An initial_focus naming a Sigil outside its
      # Octagram, or one that isn't focusable, is skipped for the flat
      # successor, so focus still lands; the FocusOrderError is returned
      # (the first one, if both layers broke the contract) for the caller to
      # raise once its post-repartition checks have run. nil otherwise.
      #
      # Once focus is repaired, the Octagrams around the focused Sigil are
      # the ones that contain focus: the Octagrams left over from step 1
      # that no longer hold it hear on_focus_leave (focus went elsewhere, or
      # nowhere), and a focused Sigil the pass moved into another Octagram
      # enters it.
      def thaum_refocus(lost:, removed:, order_before:, enclosing: {}, root: self)
        errors = []
        thaum_repair_layer_focus(root:, removed:, order_before:, enclosing:, errors:)
        if lost
          target = repair_target(lost, removed:, order_before:, enclosing:, root:, errors:)
          @thaum_repairing_focus = true
          focus(target)
        end
        contain_focus
        errors.first
      end

      # Where Tab entering `group` lands: the Sigil it last had focused, if
      # that is still inside it and can take focus; else its initial_focus;
      # else the first unit of its layer's focus order. A broken
      # initial_focus is logged, and the first unit stands in for it.
      def thaum_group_entry(group)
        remembered = group.thaum_remembered_focus
        if remembered && (group.thaum_subtree_leaves || []).any? { |leaf| leaf.equal?(remembered) } &&
           focusable_and_mounted?(remembered)
          return remembered
        end

        target = entry_initial_focus(group)
        return target if target && focusable_and_mounted?(target)

        group.thaum_edge_leaf(direction: :next, order: (group.thaum_root || self).thaum_effective_focus_order)
      end

      private

      # Every focus group around `sigil`, up to its layer root, remembers it.
      def thaum_remember_focus(sigil)
        # Not in any layer's tree: no layer root to stop at.
        return unless sigil.thaum_root

        enclosing_octagrams(sigil, root: sigil.thaum_root).each do |octagram|
          octagram.thaum_remembered_focus = sigil if octagram.focus_group?
        end
      end

      def entry_initial_focus(group)
        checked_initial_focus(group)
      rescue FocusOrderError => e
        Thaum.warn_internal(e.message, level: :warn)
        nil
      end

      def thaum_repair_layer_focus(root:, removed:, order_before:, enclosing:, errors:)
        remembered = thaum_layer_focus[root]
        return unless remembered && removed.include?(remembered)

        thaum_layer_focus[root] = repair_target(remembered, removed:, order_before:, enclosing:, root:, errors:)
      end

      # A FocusOrderError from an initial_focus goes into `errors`, and the
      # flat successor stands in for it.
      def repair_target(lost, removed:, order_before:, enclosing:, root:, errors:)
        claimed_focus(lost, root:) ||
          rebuilt_keyed_member(lost, root:) ||
          rebuilt_slot(lost, removed:, order_before:, root:) ||
          checked_enclosing_initial_focus(enclosing[lost], root:, errors:) ||
          focus_successor(lost:, removed:, order_before:, root:)
      end

      def checked_enclosing_initial_focus(octagrams, root:, errors:)
        enclosing_initial_focus(octagrams, root:)
      rescue FocusOrderError => e
        errors << e
        nil
      end

      # The Sigil the node that keyed `lost` built under its key after
      # forgetting it (ADR 0010), when it can take focus in root's tree; nil
      # otherwise. Matched by identity on `lost`, so a Sigil inside a
      # forgotten keyed Octagram never matches.
      def rebuilt_keyed_member(lost, root:)
        [root, *Tree.nodes(root)].each do |node|
          next unless node.respond_to?(:thaum_rebuilt_member)

          rebuilt = node.thaum_rebuilt_member(lost)
          next unless rebuilt.is_a?(Sigil) && !rebuilt.equal?(lost)

          return rebuilt if rebuilt.thaum_root.equal?(root) && focusable_and_mounted?(rebuilt)
        end
        nil
      end

      # When every Sigil of `order_before` left the tree (every one was
      # rebuilt, as on a resize of a tree that builds its Sigils in
      # `partition`), the Sigil in lost's slot of the same-shaped new order.
      # One still in the tree counts as surviving even if it is no longer
      # focusable. It wins over an enclosing Octagram's initial_focus, which
      # would send focus back to the Octagram's first Sigil on every resize.
      def rebuilt_slot(lost, removed:, order_before:, root:)
        return unless order_before.all? { |sigil| removed.include?(sigil) }

        same_slot(lost:, order_before:, root:)
      end

      # Innermost first; the layer root (the App, or an overlay, which is an
      # Octagram too) is not one of them: it keeps the flat successor.
      def enclosing_octagrams(sigil, root:)
        chain = []
        node = sigil.thaum_handler_parent
        while node.is_a?(Octagram) && !node.equal?(root)
          chain << node
          node = node.thaum_handler_parent
        end
        chain
      end

      # The first focusable, mounted Sigil an Octagram in `octagrams` that
      # is still in root's tree names as its initial_focus; nil if none.
      def enclosing_initial_focus(octagrams, root:)
        return if octagrams.nil? || octagrams.empty?

        live = Tree.nodes(root)
        octagrams.each do |octagram|
          next unless live.include?(octagram)

          target = checked_initial_focus(octagram)
          return target if target && focusable_and_mounted?(target)
        end
        nil
      end

      # An Octagram's initial_focus, checked: one of its own focusable
      # Sigils, or nil. A raising initial_focus is logged and counts as nil.
      def checked_initial_focus(octagram)
        target = Thaum.safe_invoke("#{octagram.class}#initial_focus") { octagram.initial_focus }
        return if target.nil?

        unless (octagram.thaum_subtree_leaves || []).any? { |leaf| leaf.equal?(target) }
          raise FocusOrderError,
                "#{octagram.class}#initial_focus returned #{target.class}, which is not a Sigil inside it; " \
                "return one of its own Sigils, or nil to defer to the enclosing Octagram"
        end
        return target if target.focusable?

        raise FocusOrderError, "#{octagram.class}#initial_focus returned #{target.class}, which is not focusable"
      end

      # Move focus to `sigil` and run the hooks: on_blur for the Sigil that
      # had it, then on_focus_leave and on_focus_enter for the Octagrams
      # that stop and start containing focus (see contain_focus), then
      # on_focus for `sigil` if it still holds focus.
      # A hook error that escapes safe_invoke takes the focus that hook
      # asked for with it, so it can't take over the next change.
      def change_focus(sigil)
        finished = false
        old = @focused_sigil
        @focused_sigil = sigil
        thaum_remember_focus(sigil) if sigil
        @thaum_changing_focus = true
        Thaum.safe_invoke("#{old.class}#on_blur") { blur(old) }
        # Not mounted yet (focused from App#on_mount, or from an on_mount
        # earlier in the same pass): on_focus waits for its on_mount, and
        # on_focus_enter with it (see contain_focus).
        @focus_awaiting_mount = sigil if sigil && @awaiting_mount&.include?(sigil)
        contain_focus
        if sigil && @focused_sigil.equal?(sigil) && !@focus_awaiting_mount.equal?(sigil)
          Thaum.safe_invoke("#{sigil.class}#on_focus") { sigil.on_focus }
        end
        request_redraw
        finished = true
      ensure
        @thaum_changing_focus = false
        @thaum_waiting_focus = nil unless finished
      end

      def count_keyboard_request
        @thaum_keyboard_requests = thaum_keyboard_requests + 1
      end

      # A Sigil whose on_focus is still waiting for its mount never got
      # on_focus, so it gets no on_blur either.
      def blur(sigil)
        return unless sigil
        return @focus_awaiting_mount = nil if @focus_awaiting_mount.equal?(sigil)

        sigil.on_blur
      end

      # The first Sigil a node in the tree claims focus for, in place of
      # `lost`; nil when none does.
      def claimed_focus(lost, root: self)
        Tree.walk(root) do |node|
          next unless node.respond_to?(:thaum_claim_focus)

          claimed = node.thaum_claim_focus(lost)
          return claimed if claimed
        end
        nil
      end

      def focus_successor(lost:, removed:, order_before:, root: self)
        next_survivor(lost, removed:, order_before:) ||
          root.thaum_effective_focus_order.find { |s| focusable_and_mounted?(s) }
      end

      # The next Sigil after `lost` in `order_before` that is still in the
      # tree, wrapping; nil when none survived.
      def next_survivor(lost, removed:, order_before:)
        idx = order_before.index(lost) || -1
        order_before.rotate(idx + 1).find { |s| !removed.include?(s) && focusable_and_mounted?(s) }
      end

      # The Sigil at lost's position in the new focus order, when the new
      # order has the same shape (same classes, same order) as the old one.
      def same_slot(lost:, order_before:, root: self)
        now = root.thaum_effective_focus_order
        return unless now.map(&:class) == order_before.map(&:class)

        candidate = now[order_before.index(lost) || now.size]
        candidate if candidate && focusable_and_mounted?(candidate)
      end

      # Focusable, mounted, and in a layer that is not ending and does not
      # hold the keyboard.
      def in_covered_layer?(sigil)
        focusable_and_mounted?(sigil) && !thaum_ending_overlays.key?(sigil.thaum_root) &&
          !sigil.thaum_root.equal?(thaum_keyboard_root)
      end

      # Mounted here means in its root's leaf index: the App's, or an
      # overlay's for a Sigil laid out in one.
      def focusable_and_mounted?(sigil)
        sigil.focusable? && (sigil.thaum_root&.thaum_leaf_sigils || []).include?(sigil)
      end
    end
  end
end
