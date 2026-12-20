# frozen_string_literal: true

module Thaum
  module Concerns
    # Included by App.
    module FocusHandoff
      # --- Focus ---

      def focus(sigil)
        return if @modal_sigil || @making_way_for_modal
        return if @focused_sigil.equal?(sigil)
        return if sigil && !focusable_and_mounted?(sigil)
        # A Sigil in a layer that does not hold the keyboard is focused when
        # its layer gets the keyboard back.
        return thaum_layer_focus[sigil.thaum_root] = sigil if sigil && !sigil.thaum_root.equal?(thaum_keyboard_root)

        old = @focused_sigil
        @focused_sigil = sigil
        Thaum.safe_invoke("#{old.class}#on_blur") { blur(old) }
        # Not mounted yet (focused from App#on_mount, or from an on_mount
        # earlier in the same pass): on_focus waits for its on_mount.
        if sigil && @awaiting_mount&.include?(sigil)
          @focus_awaiting_mount = sigil
        elsif sigil
          Thaum.safe_invoke("#{sigil.class}#on_focus") { sigil.on_focus }
        end
        request_render
      end

      # Framework-internal: called right after `sigil` mounts. Fires the
      # on_focus that focus deferred, if the Sigil is still focused.
      def thaum_focus_after_mount(sigil)
        return unless @focus_awaiting_mount.equal?(sigil)

        @focus_awaiting_mount = nil
        Thaum.safe_invoke("#{sigil.class}#on_focus") { sigil.on_focus } if @focused_sigil.equal?(sigil)
      end

      def focus_next
        return if @modal_sigil

        leaves = thaum_keyboard_root.thaum_effective_focus_order
        return if leaves.empty?

        idx = @focused_sigil ? (leaves.index(@focused_sigil) || -1) : -1
        focus(leaves[(idx + 1) % leaves.size])
      end

      def focus_prev
        return if @modal_sigil

        leaves = thaum_keyboard_root.thaum_effective_focus_order
        return if leaves.empty?

        idx = @focused_sigil ? (leaves.index(@focused_sigil) || 0) : 0
        focus(leaves[(idx - 1) % leaves.size])
      end

      def focused_sigil = @focused_sigil

      def initial_focus
        (@leaf_sigils || []).find(&:focusable?)
      end

      # Layout#repartition repairs focus in two steps so a removed Sigil is
      # blurred before its on_unmount, and a newly added successor is focused
      # only after it is wired and mounted.
      #
      # Step 1, before the removed Sigils unmount: if the focused Sigil was
      # removed, blur it and return it (nil otherwise).
      def thaum_release_focus(removed:)
        lost = @focused_sigil
        return unless lost && removed.include?(lost)

        @focused_sigil = nil
        Thaum.safe_invoke("#{lost.class}#on_blur") { blur(lost) }
        request_render
        lost
      end

      # Step 2, after the new Sigils mount: focus the next surviving Sigil
      # after `lost` in `order_before` (the thaum_effective_focus_order captured
      # before repartition), wrapping; else, when every Sigil was rebuilt
      # into the same structure (a resize of an app that builds Sigils in
      # `partition`), the Sigil in lost's slot; else the first focusable in
      # the new order; else nothing. A node in the tree that answers
      # thaum_claim_focus(lost) with a Sigil (a Codex whose page was turned) wins
      # over all of these. While a modal is up, the saved focus it will
      # restore is repaired the same way, without callbacks. `root` is the
      # tree the repartition ran in (the App, or an overlay): the successor
      # and any claim come from that tree only.
      #
      # A covered layer's remembered focus (see Concerns::OverlayStack) is
      # repaired the same way, from the layer's own tree.
      def thaum_refocus(lost:, removed:, order_before:, root: self)
        if @previous_focus && removed.include?(@previous_focus)
          @previous_focus = claimed_focus(@previous_focus) ||
                            focus_successor(lost: @previous_focus, removed:, order_before:)
        end
        thaum_repair_layer_focus(root:, removed:, order_before:)
        focus(claimed_focus(lost, root:) || focus_successor(lost:, removed:, order_before:, root:)) if lost
      end

      private

      def thaum_repair_layer_focus(root:, removed:, order_before:)
        remembered = thaum_layer_focus[root]
        return unless remembered && removed.include?(remembered)

        thaum_layer_focus[root] = claimed_focus(remembered, root:) ||
                                  focus_successor(lost: remembered, removed:, order_before:, root:)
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
        idx = order_before.index(lost) || -1
        rotated = order_before.rotate(idx + 1)
        rotated.find { |s| !removed.include?(s) && focusable_and_mounted?(s) } ||
          same_slot(lost:, order_before:, root:) ||
          root.thaum_effective_focus_order.find { |s| focusable_and_mounted?(s) }
      end

      # The Sigil at lost's position in the new focus order, when the new
      # order has the same shape (same classes, same order) as the old one.
      def same_slot(lost:, order_before:, root: self)
        now = root.thaum_effective_focus_order
        return unless now.map(&:class) == order_before.map(&:class)

        candidate = now[order_before.index(lost) || now.size]
        candidate if candidate && focusable_and_mounted?(candidate)
      end

      # Mounted here means in its root's leaf index: the App's, or an
      # overlay's for a Sigil laid out in one.
      def focusable_and_mounted?(sigil)
        sigil.focusable? && (sigil.thaum_root&.thaum_leaf_sigils || []).include?(sigil)
      end
    end
  end
end
