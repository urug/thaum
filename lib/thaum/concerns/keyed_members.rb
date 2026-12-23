# frozen_string_literal: true

module Thaum
  module Concerns
    # Included by Layout (and so App and Octagram).
    # `member(key) { ... }` for any Layout node (App, Octagram, Overlay, or a
    # Layout-only root).
    # `partition` re-runs on every resize, resume and repartition, and the
    # repartition diff compares nodes by identity, so a Member (Sigil or
    # Octagram) built inline is unmounted and replaced each pass, losing typed
    # text, cursor, focus and timers. This keeps one instance per key per
    # Layout node instead, until the node forgets the key.
    module KeyedMembers
      private

      # The Member the block builds the first time this Layout node sees
      # `key`, and that same instance on every later call. Keys compare with
      # `eql?` (`[:row, id]` works) and are scoped to this node: the same key
      # in two Octagrams gives two instances. The block runs once, so change
      # state later through the Member's readers and writers (or
      # `rerenders_on`) rather than by expecting the block to re-run. A block
      # that raises keeps nothing. A key left out of a pass keeps its
      # instance, so a conditionally shown Member comes back with its state;
      # only `forget` drops one.
      #
      # Without a block it only looks the key up, so a handler can write
      # `member(:name).value`. Looking up a key that isn't built yet (or was
      # forgotten) raises KeyError.
      def member(key)
        @thaum_members ||= {}
        return @thaum_members[key] if @thaum_members.key?(key)
        raise KeyError, "member(#{key.inspect}) isn't built yet: pass a block the first time" unless block_given?

        @thaum_members[key] = yield
      end

      # Drop the Member kept under `key`, so the next pass builds a fresh
      # one. Returns the dropped instance, or nil. It does not repartition:
      # the old Member stays mounted until the next `repartition`, which
      # unmounts it.
      def forget(key) = @thaum_members&.delete(key)

      # One node can't fill two regions: the second placement would take its
      # rect and leave the first region blank. Reusing a key in the same
      # partition (or placing one instance variable twice) does exactly that,
      # so it raises. Called by Layout#place_child.
      def reject_second_placement(child)
        return unless @subtree_children.any? { |placed| placed.equal?(child) }

        raise LayoutError,
              "#{child.class} is placed in two regions of #{self.class}#partition; " \
              "regions shown at the same time need their own instance (a distinct member key)"
      end
    end
  end
end
