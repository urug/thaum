# frozen_string_literal: true

module Thaum
  # Framework-internal mount/unmount for Sigils and Octagrams. Tracks
  # whether each node is mounted so on_mount fires once per stay in the
  # tree, however many paths reach it (startup walk, repartition, overlay),
  # and on_unmount fires only for a node that was mounted.
  module Lifecycle
    module_function

    # Returns true when this call mounted the node, false when it already was.
    def mount(node)
      return false if node.thaum_mounted

      node.thaum_check_mapped_methods! if node.respond_to?(:thaum_check_mapped_methods!)
      node.thaum_mounted = true
      Thaum.safe_invoke("#{node.class}#on_mount") { node.on_mount }
      true
    end

    # Timers are cancelled and a Sigil's pointer state is reset even for a
    # node that never mounted: leaving the tree always ends them, even when
    # on_unmount raises.
    def unmount(node)
      if node.thaum_mounted
        node.thaum_mounted = false
        Thaum.safe_invoke("#{node.class}#on_unmount") { node.on_unmount }
      end
      node.thaum_cancel_timers
      return unless node.is_a?(Sigil)

      Runtime::Dispatch.forget_captor(node)
      Thaum.safe_invoke("#{node.class}#reset_pointer_state") { node.reset_pointer_state }
    end

    # Unmount and cut the node off from the App: a node that has left the
    # tree (repartitioned away, or in an overlay that ended) can no longer
    # emit into the App or repartition itself back in.
    # thaum_mounted becomes false (never nil), which marks the node as
    # detached rather than never mounted.
    def detach(node)
      unmount(node)
      node.thaum_mounted  = false
      node.thaum_app      = nil
      node.thaum_root     = nil
      node.thaum_handler_parent = nil
    end
  end
end
