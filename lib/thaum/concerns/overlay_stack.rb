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

      # Framework-internal: the layer holding the keyboard, the topmost
      # overlay that took focus, or else the App.
      def thaum_keyboard_root = @thaum_keyboard_root || self

      # Framework-internal: lay out `overlay` at the screen rect, wire its
      # tree with itself as root, mount it and put it on top of the stack.
      # An overlay that takes focus becomes the keyboard layer: the Sigil
      # that had the keyboard is blurred first, and the overlay's
      # initial_focus is focused once its Sigils are mounted.
      def thaum_open_overlay(overlay)
        overlay.thaum_app            = self
        overlay.thaum_handler_parent = self
        overlay.thaum_run_partition(rect: thaum_screen_rect)
        takes_focus = Thaum.safe_invoke("#{overlay.class}#focusable?") { overlay.focusable? }
        thaum_cover_keyboard_layer if takes_focus
        (@thaum_overlays ||= []) << overlay
        overlay.thaum_wire_handler_parents(handler_parent: overlay, app: self, root: overlay)

        nodes = [overlay]
        Tree.walk(overlay) { |n| nodes << n if n.is_a?(Sigil) || n.is_a?(Octagram) }
        thaum_awaiting_mount(nodes) { nodes.each { |n| thaum_mount_node(n) } }
        thaum_take_keyboard(overlay) if takes_focus
        request_render
        overlay
      end

      private

      # Blur the Sigil holding the keyboard.
      def thaum_cover_keyboard_layer
        covered = @focused_sigil
        @focused_sigil = nil
        Thaum.safe_invoke("#{covered.class}#on_blur") { blur(covered) } if covered
      end

      def thaum_take_keyboard(root)
        @thaum_keyboard_root = root
        initial = Thaum.safe_invoke("#{root.class}#initial_focus") { root.initial_focus }
        focus(initial) if initial
      end

      def thaum_screen_rect = @screen_rect || @rect || Rect.new(x: 0, y: 0, width: 0, height: 0)
    end
  end
end
