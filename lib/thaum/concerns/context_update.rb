# frozen_string_literal: true

module Thaum
  module Concerns
    # Included by App.
    #
    # The App's context snapshot and the mount protocol around it.
    # update_context skips a node still awaiting its mount, and mount_node
    # hands the current context, if any, to each node right after its
    # on_mount, so a node is not updated before it has mounted. A node
    # whose own on_mount calls update_context is past that wait: it gets
    # that update during on_mount and again from mount_node afterward.
    #
    # Both halves share @context, @in_on_update and @awaiting_mount.
    # Concerns::FocusHandoff#focus also reads @awaiting_mount, to defer
    # on_focus until the Sigil has mounted.
    module ContextUpdate
      # --- Context ---

      def update_context(hash)
        cloned = deep_frozen_copy(hash)
        @context = cloned
        @in_on_update = true
        begin
          deliver_update(cloned)
          # Modal Sigil receives on_update last, after the layout tree.
          @modal_sigil&.on_update(cloned)
        ensure
          @in_on_update = false
        end
        request_render
      end

      # --- Mounting (framework-internal) ---
      #
      # Called by Runtime#start, Layout#repartition_pass and Concerns::Modal.

      # Mount `nodes` inside the block, each through
      # mount_node. Until its turn a node is skipped by update_context, so an
      # update pushed from an earlier on_mount reaches it after its own
      # on_mount, once, rather than before it and again after.
      def awaiting_mount(nodes)
        @awaiting_mount ||= Set.new.compare_by_identity
        added = nodes.reject { |n| @awaiting_mount.include?(n) }
        @awaiting_mount.merge(added)
        yield
      ensure
        @awaiting_mount.subtract(added)
      end

      # Mount `node`, then hand it the current context, if any — so a node
      # mounted after update_context does not wait for the next update.
      def mount_node(node)
        @awaiting_mount&.delete(node)
        return unless Lifecycle.mount(node)

        deliver_context(node)
        focus_after_mount(node) if node.is_a?(Sigil)
      end

      # No-op before the first update_context.
      def deliver_context(node)
        return unless @context

        was_in_update = @in_on_update
        @in_on_update = true
        begin
          Thaum.safe_invoke("#{node.class}#on_update") { node.on_update(@context) }
        ensure
          @in_on_update = was_in_update
        end
      end

      private

      # An on_update that repartitions must not reach the nodes it removed,
      # and a node still awaiting its mount (an update pushed from another
      # node's on_mount) waits for mount_node to deliver the context.
      def deliver_update(context)
        Tree.walk_mounted(self) do |node|
          next unless node.is_a?(Sigil) || node.is_a?(Octagram)

          node.on_update(context) unless @awaiting_mount&.include?(node)
        end
      end

      # Subscribers get an immutable snapshot, decoupled from the caller:
      # Hash and Array containers are copied before freezing, so the
      # caller's own objects are never frozen and later mutations by the
      # caller don't leak into the snapshot. Leaf values are shared as-is.
      def deep_frozen_copy(obj)
        case obj
        when Hash
          obj.dup.transform_values! { |v| deep_frozen_copy(v) }.freeze
        when Array
          obj.dup.map! { |v| deep_frozen_copy(v) }.freeze
        else
          obj
        end
      end
    end
  end
end
