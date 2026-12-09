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

      # Called by Layout#repartition, before the removed Sigils' on_unmount,
      # so focus never stays on a Sigil that has left the tree. `order_before`
      # is the effective_focus_order captured before the repartition. Focus
      # moves to the next surviving Sigil after the removed one in that order
      # (wrapping), else the first of the new order, else nil. While a modal
      # is up, the saved focus it will restore is repaired the same way.
      def reconcile_focus(removed:, order_before:)
        return if removed.empty?

        if @previous_focus && removed.include?(@previous_focus)
          @previous_focus = focus_successor(lost: @previous_focus, removed:, order_before:)
        end
        return unless @focused_sigil && removed.include?(@focused_sigil)

        focus(focus_successor(lost: @focused_sigil, removed:, order_before:))
      end

      private

      def focus_successor(lost:, removed:, order_before:)
        idx = order_before.index(lost) || -1
        rotated = order_before.rotate(idx + 1)
        rotated.find { |s| !removed.include?(s) && focusable_and_mounted?(s) } ||
          effective_focus_order.find { |s| focusable_and_mounted?(s) }
      end

      def focusable_and_mounted?(sigil)
        sigil.focusable? && (@leaf_sigils || []).include?(sigil)
      end
    end
  end
end
