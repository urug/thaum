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
          Tree.walk(self) do |node|
            next unless node.is_a?(Sigil) || node.is_a?(Octagram)

            node.on_update(cloned)
          end
          # Modal Sigil receives on_update last, after the layout tree.
          @modal_sigil&.on_update(cloned)
        ensure
          @in_on_update = false
        end
        request_render
      end

      private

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
