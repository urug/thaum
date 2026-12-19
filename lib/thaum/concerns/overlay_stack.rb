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
      def thaum_keyboard_root = thaum_focus_layers.last || self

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
        thaum_focus_layers << overlay if takes_focus
        overlay.thaum_wire_handler_parents(handler_parent: overlay, app: self, root: overlay)

        nodes = [overlay]
        Tree.walk(overlay) { |n| nodes << n if n.is_a?(Sigil) || n.is_a?(Octagram) }
        thaum_awaiting_mount(nodes) { nodes.each { |n| thaum_mount_node(n) } }
        thaum_take_keyboard(overlay) if takes_focus
        request_render
        overlay
      end

      # Framework-internal: take `overlay` off the stack. Its focused Sigil
      # is blurred, its nodes unmount and detach, and, if it held the
      # keyboard, the layer now on top of the focus layers gets it back:
      # the Sigil that layer last focused, or else its initial_focus.
      # Closing an overlay that is not open does nothing.
      def thaum_close_overlay(overlay)
        return unless thaum_overlays.any? { |o| o.equal?(overlay) }

        held = thaum_keyboard_root.equal?(overlay)
        thaum_release_keyboard if held
        @thaum_overlays.delete_if { |o| o.equal?(overlay) }
        thaum_focus_layers.delete_if { |o| o.equal?(overlay) }
        thaum_layer_focus.delete(overlay)
        thaum_detach_overlay(overlay)
        thaum_take_keyboard(thaum_keyboard_root) if held
        request_render
        nil
      end

      private

      # Overlays that took focus, bottom first. The last holds the keyboard.
      def thaum_focus_layers = (@thaum_focus_layers ||= [])

      # The Sigil each covered layer had focused, for when it gets the
      # keyboard back. focus on a Sigil in a covered layer records it here.
      def thaum_layer_focus = (@thaum_layer_focus ||= {}.compare_by_identity)

      # Blur the Sigil holding the keyboard and remember it for its layer.
      def thaum_cover_keyboard_layer
        covered = @focused_sigil
        thaum_layer_focus[thaum_keyboard_root] = covered
        @focused_sigil = nil
        Thaum.safe_invoke("#{covered.class}#on_blur") { blur(covered) } if covered
      end

      # Blur the keyboard layer's focused Sigil before its layer closes.
      def thaum_release_keyboard
        lost = @focused_sigil
        @focused_sigil = nil
        Thaum.safe_invoke("#{lost.class}#on_blur") { blur(lost) } if lost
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

      def thaum_screen_rect = @screen_rect || @rect || Rect.new(x: 0, y: 0, width: 0, height: 0)
    end
  end
end
