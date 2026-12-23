# frozen_string_literal: true

module Thaum
  module Concerns
    # Included by App.
    #
    # The App's context snapshot and the mount protocol around it.
    # update_context skips a node still awaiting its mount, and thaum_mount_node
    # hands the current context, if any, to each node right after its
    # on_mount, so a node is not updated before it has mounted. Only App
    # code calls update_context, but a node's on_mount can still cause one:
    # it emits, and the App's mapping updates the context before on_mount
    # returns. That node is past the wait: it gets the update during
    # on_mount, and thaum_mount_node does not repeat it.
    #
    # Both halves share @context, @in_on_update, @awaiting_mount and
    # @mounting.
    # Work that may not run during a delivery (a Codex's turn notices: their
    # emit would raise) waits in thaum_after_update until the flag clears.
    # Concerns::FocusHandoff#focus also reads @awaiting_mount, to defer
    # on_focus until the Sigil has mounted.
    module ContextUpdate
      # Framework-internal, for Codex: run the block once the delivery under
      # way has finished, after every node (overlays' included) has had the
      # context. Inside a mount batch that is once the batch has finished,
      # so the nodes mounted after this one have had it too. One block per
      # owner; a second call keeps the first.
      def thaum_after_update(owner, &block)
        (@after_update ||= {}.compare_by_identity)[owner] ||= block
      end

      # --- Mounting (framework-internal) ---
      #
      # Called by Runtime#start, Layout#repartition_pass and Concerns::OverlayStack.

      # Mount `nodes` inside the block, each through
      # thaum_mount_node. Until its turn a node is skipped by update_context, so an
      # update made during an earlier node's on_mount reaches it after its own
      # on_mount, once, rather than before it and again after.
      def thaum_awaiting_mount(nodes)
        @mount_batches = @mount_batches.to_i + 1
        @awaiting_mount ||= Set.new.compare_by_identity
        added = nodes.reject { |n| @awaiting_mount.include?(n) }
        @awaiting_mount.merge(added)
        yield
      ensure
        @awaiting_mount.subtract(added)
        @mount_batches -= 1
        run_after_update
      end

      # Mount `node`, then hand it the current context, if any — so a node
      # mounted after update_context does not wait for the next update.
      # A node already handed the current context during its own on_mount
      # (it emitted and the App's mapping updated the context) is not handed
      # it again.
      def thaum_mount_node(node)
        @awaiting_mount&.delete(node)
        (@mounting ||= {}.compare_by_identity)[node] = nil
        begin
          mounted = Lifecycle.mount(node)
        ensure
          handed = @mounting.delete(node)
        end
        return unless mounted

        thaum_deliver_context(node) unless handed.equal?(@context)
        thaum_focus_after_mount(node) if node.is_a?(Sigil)
      end

      # No-op before the first update_context.
      def thaum_deliver_context(node)
        return unless @context

        was_in_update = @in_on_update
        @in_on_update = true
        begin
          Thaum.safe_invoke("#{node.class}#on_update") { node.on_update(@context) }
        ensure
          @in_on_update = was_in_update
          run_after_update
        end
      end

      private

      # Replace the App's context with `hash` (no merge) and hand it to every
      # mounted node, then request a render. Private: only the App's own code
      # (its on_mount, event_mapping targets, on_event) updates the context.
      # The snapshot is whole, and a node knows neither the App's other keys
      # nor what another node last pushed, so a node that wants app-wide
      # state changed emits an Event and the App builds the snapshot.
      def update_context(hash)
        cloned = deep_frozen_copy(hash)
        @context = cloned
        @in_on_update = true
        begin
          deliver_update(cloned)
        ensure
          @in_on_update = false
          run_after_update
        end
        request_render
      end

      # An on_update that repartitions must not reach the nodes it removed,
      # and a node still awaiting its mount (an update made during another
      # node's on_mount) waits for thaum_mount_node to deliver the context.
      #
      # Then each open overlay, bottom first, the overlay before its nodes.
      # A stack change made from an on_update waits for the delivery to end,
      # so the list cannot change under it. The App counts repartitions
      # inside an overlay, so the walk takes the App's generation.
      def deliver_update(context)
        deliver_update_under(self, context)
        thaum_layers.each do |overlay|
          hand_update(overlay, context)
          deliver_update_under(overlay, context)
        end
      end

      def deliver_update_under(root, context)
        Tree.walk_mounted(root, generation_of: self) do |node|
          next unless node.is_a?(Sigil) || node.is_a?(Octagram)

          hand_update(node, context) unless @awaiting_mount&.include?(node)
        end
      end

      # Notes what a node still in its on_mount was handed, for
      # thaum_mount_node.
      def hand_update(node, context)
        @mounting[node] = context if @mounting&.key?(node)
        node.on_update(context)
      end

      # Waits while a delivery or a mount batch is still under way. Taken
      # before it runs, so a block that updates the context again queues for
      # that delivery rather than this one.
      def run_after_update
        return if @in_on_update || @mount_batches.to_i.positive?

        pending = @after_update
        return if pending.nil? || pending.empty?

        @after_update = nil
        pending.each_value(&:call)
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
