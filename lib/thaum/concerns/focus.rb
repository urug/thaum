# frozen_string_literal: true

module Thaum
  module Concerns
    module Focus
      # --- Focus ---

      def focus(sigil)
        return if @modal_sigil
        return if @focused_sigil.equal?(sigil)
        return if sigil && !focusable_and_mounted?(sigil)

        old = @focused_sigil
        @focused_sigil = sigil
        old&.on_blur
        sigil&.on_focus
        request_render
      end

      def focus_next
        return if @modal_sigil

        leaves = effective_focus_order
        return if leaves.empty?

        idx = @focused_sigil ? (leaves.index(@focused_sigil) || -1) : -1
        focus(leaves[(idx + 1) % leaves.size])
      end

      def focus_prev
        return if @modal_sigil

        leaves = effective_focus_order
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
      def release_focus(removed:)
        lost = @focused_sigil
        return unless lost && removed.include?(lost)

        @focused_sigil = nil
        Thaum.safe_invoke("#{lost.class}#on_blur") { lost.on_blur }
        request_render
        lost
      end

      # Step 2, after the new Sigils mount: focus the next surviving Sigil
      # after `lost` in `order_before` (the effective_focus_order captured
      # before repartition), wrapping; else, when every Sigil was rebuilt
      # into the same structure (a resize of an app that builds Sigils in
      # `partition`), the Sigil in lost's slot; else the first focusable in
      # the new order; else nothing. While a modal is up, the saved focus it will
      # restore is repaired the same way, without callbacks.
      def refocus(lost:, removed:, order_before:)
        if @previous_focus && removed.include?(@previous_focus)
          @previous_focus = focus_successor(lost: @previous_focus, removed:, order_before:)
        end
        focus(focus_successor(lost:, removed:, order_before:)) if lost
      end

      private

      def focus_successor(lost:, removed:, order_before:)
        idx = order_before.index(lost) || -1
        rotated = order_before.rotate(idx + 1)
        rotated.find { |s| !removed.include?(s) && focusable_and_mounted?(s) } ||
          same_slot(lost:, order_before:) ||
          effective_focus_order.find { |s| focusable_and_mounted?(s) }
      end

      # The Sigil at lost's position in the new focus order, when the new
      # order has the same shape (same classes, same order) as the old one.
      def same_slot(lost:, order_before:)
        now = effective_focus_order
        return unless now.map(&:class) == order_before.map(&:class)

        candidate = now[order_before.index(lost) || now.size]
        candidate if candidate && focusable_and_mounted?(candidate)
      end

      def focusable_and_mounted?(sigil)
        sigil.focusable? && (@leaf_sigils || []).include?(sigil)
      end
    end
  end
end
