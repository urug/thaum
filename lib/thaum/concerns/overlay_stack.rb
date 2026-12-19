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

      # Framework-internal: lay out `overlay` at the screen rect, wire its
      # tree with itself as root, mount it and put it on top of the stack.
      def thaum_open_overlay(overlay)
        (@thaum_overlays ||= []) << overlay
        overlay.thaum_app            = self
        overlay.thaum_handler_parent = self
        overlay.thaum_run_partition(rect: thaum_screen_rect)
        overlay.thaum_wire_handler_parents(handler_parent: overlay, app: self, root: overlay)

        nodes = [overlay]
        Tree.walk(overlay) { |n| nodes << n if n.is_a?(Sigil) || n.is_a?(Octagram) }
        thaum_awaiting_mount(nodes) { nodes.each { |n| thaum_mount_node(n) } }
        request_render
        overlay
      end

      private

      def thaum_screen_rect = @screen_rect || @rect || Rect.new(x: 0, y: 0, width: 0, height: 0)
    end
  end
end
