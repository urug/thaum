# frozen_string_literal: true

module Thaum
  module Concerns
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

      # Called by repartition right after a node's on_mount, so a node added
      # after update_context starts from the current context instead of
      # waiting for the next update. No-op before the first update_context.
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

      # An on_update that repartitions must not reach the nodes it removed;
      # the nodes it mounted get this context from deliver_context instead.
      def deliver_update(context)
        Tree.walk_mounted(self) do |node|
          node.on_update(context) if node.is_a?(Sigil) || node.is_a?(Octagram)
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
