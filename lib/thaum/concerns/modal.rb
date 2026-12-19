# frozen_string_literal: true

module Thaum
  module Concerns
    # Included by App.
    module Modal
      # --- Modal ---

      # Show a modal Sigil as an overlay above the layout tree. width/height
      # are required; x/y are optional terminal-absolute coords — when nil
      # the modal is centered on the current terminal size. Calling show_modal
      # while a modal is already active fires on_blur + on_unmount on the
      # outgoing modal, cancels its timers, and replaces it. The previously-focused Sigil (from
      # before any modal was shown) is preserved so hide_modal can restore it.
      #
      # Ignored (returns nil) when called from the on_blur or on_unmount of
      # what another show_modal is replacing or covering: that call's modal
      # is the one that ends up shown.
      def show_modal(sigil:, width:, height:, x: nil, y: nil)
        return if @making_way_for_modal

        centered = x.nil? && y.nil?
        make_way_for_modal

        rect = compute_modal_rect(width: width, height: height, x: x, y: y)

        @modal_sigil      = sigil
        @modal_rect       = rect
        @modal_centered   = centered
        @modal_decl_w     = width
        @modal_decl_h     = height
        sigil.thaum_app            = self
        sigil.thaum_root           = self
        sigil.thaum_handler_parent = self
        sigil.rect = rect

        thaum_mount_node(sigil)
        Thaum.safe_invoke("#{sigil.class}#on_focus") { sigil.on_focus }

        request_render
        sigil
      end

      def hide_modal
        sigil = @modal_sigil
        return if sigil.nil? || @making_way_for_modal

        # Only the modal can hold a capture now. It is torn down below
        # (unmount resets its pointer state), so it hears no leave, and
        # whatever is left of its drag goes nowhere.
        self.thaum_mouse_capture = Runtime::Dispatch::SWALLOW if thaum_mouse_capture
        # Cleared before any callback: on_blur and on_unmount may call
        # hide_modal (now a no-op) or show the next modal.
        clear_modal_state
        Thaum.safe_invoke("#{sigil.class}#on_blur") { sigil.on_blur }
        # Unless on_blur showed this same Sigil again, so it never left.
        unless sigil.equal?(@modal_sigil)
          Lifecycle.detach(sigil)
          sigil.rect = nil
        end
        # A next modal now holds focus; @previous_focus waits for it.
        restore_previous_focus unless @modal_sigil

        request_render
        nil
      end

      def modal_active? = !@modal_sigil.nil?

      # Framework-internal: the run loop's initial focus when App#on_mount
      # opened a modal. Saved (without on_focus) for hide_modal to restore,
      # unless a focus was already saved.
      def thaum_seed_focus_under_modal(sigil)
        return if @previous_focus

        @previous_focus = sigil
      end

      # Called by the framework on ResizeEvent after the layout repartitions.
      # Re-centers a default-centered modal on the new terminal dimensions.
      # Modals with explicit x/y stay put.
      def thaum_recompute_modal_rect
        return unless @modal_sigil && @modal_centered

        @modal_rect = compute_modal_rect(width: @modal_decl_w, height: @modal_decl_h, x: nil, y: nil)
        @modal_sigil.rect = @modal_rect
      end

      private

      # Cancel a held capture, then blur and detach the active modal, or save
      # and blur the focused Sigil under a first one. Until this returns, show_modal, hide_modal and
      # focus do nothing, so these callbacks can't recurse or leave behind a
      # modal the incoming one would overwrite.
      def make_way_for_modal
        @making_way_for_modal = true
        # The pointer now belongs to the modal: a drag under it ends here,
        # and the Sigil that held it hears on_mouse_leave.
        Runtime::Dispatch.cancel_capture(app: self, swallow: true)
        if (outgoing = @modal_sigil)
          Thaum.safe_invoke("#{outgoing.class}#on_blur") { outgoing.on_blur }
          Lifecycle.detach(outgoing)
          outgoing.rect = nil
        elsif (covered = @focused_sigil)
          @previous_focus = covered
          @focused_sigil  = nil
          Thaum.safe_invoke("#{covered.class}#on_blur") { covered.on_blur }
        end
      ensure
        @making_way_for_modal = false
      end

      def clear_modal_state
        @modal_sigil    = nil
        @modal_rect     = nil
        @modal_centered = false
        @modal_decl_w   = nil
        @modal_decl_h   = nil
      end

      # A focus the closing modal's callbacks already set wins over the
      # saved one.
      def restore_previous_focus
        restored = @previous_focus
        @previous_focus = nil
        return if @focused_sigil || !restored || !focusable_and_mounted?(restored)

        @focused_sigil = restored
        Thaum.safe_invoke("#{restored.class}#on_focus") { restored.on_focus }
      end

      # Compute the modal's terminal-absolute rect from declared size + optional
      # x/y. When x/y are nil, centers on the App's current rect (set by
      # thaum_run_partition to the terminal's dimensions). Overflow is allowed —
      # the Buffer drops out-of-bounds cells at paint time.
      def compute_modal_rect(width:, height:, x:, y:)
        app_rect = @screen_rect || @rect || Rect.new(x: 0, y: 0, width: 0, height: 0)
        cx = x.nil? ? app_rect.x + ((app_rect.width  - width)  / 2) : x
        cy = y.nil? ? app_rect.y + ((app_rect.height - height) / 2) : y
        Rect.new(x: cx, y: cy, width: width, height: height)
      end
    end
  end
end
