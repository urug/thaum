# frozen_string_literal: true

module Thaum
  class TreeView
    # What survives TreeView#roots=: the old expanded nodes and cursor, mapped
    # to their counterparts among new_roots. Only loaded children are searched,
    # and expansion carries only to nodes with loaded children. With key:, nodes
    # match by key (a nil key never matches; the first node with a key wins).
    # Without it, only the same Node objects match. The cursor's ancestors are
    # expanded so it stays visible; with no match it goes to the first root.
    class CarryOver
      attr_reader :expanded, :current

      # A key: that raises is reported, and matching falls back to identity.
      def self.call(key: nil, **state)
        (key && Thaum.safe_invoke("Thaum::TreeView#key") { new(**state, key: key) }) || new(**state)
      end

      def initialize(new_roots:, expanded:, current:, key: nil)
        @paths = {}.compare_by_identity
        walk(new_roots, [])
        @match    = key ? by_key(key) : ->(old) { old if @paths.key?(old) }
        @expanded = Set.new.compare_by_identity.merge(expanded.filter_map { |old| openable(@match.call(old)) })
        @current  = (current && @match.call(current)) || new_roots.first
        reveal(@current)
      end

      private

      # Records each loaded node's path from its root, first occurrence wins.
      def walk(nodes, trail)
        nodes.each do |n|
          next if @paths.key?(n)

          @paths[n] = trail + [n]
          walk(n.children, @paths[n]) if n.children
        end
      end

      # Expansion carries only to a node that can open without loading.
      def openable(node) = (node if node&.children&.any?)

      def reveal(node)
        @paths.fetch(node, [])[0...-1].each { |ancestor| @expanded << ancestor }
      end

      def by_key(key)
        index = {}
        @paths.each_key do |n|
          k = key.call(n)
          index[k] ||= n unless k.nil?
        end
        ->(old) { index[key.call(old)] }
      end
    end
    private_constant :CarryOver
  end
end
