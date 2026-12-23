# frozen_string_literal: true

module Thaum
  module Concerns
    # Constants KeyedMembers uses, kept out of the module itself: a constant
    # inside it would hide a user's top-level constant of the same name in
    # every Layout. See test/test_mixin_constants.rb.
    module KeyedMembersInternals
      # What a forget recorded: the key, the forget's serial, and the first
      # instance built under the key after it (nil until one is built).
      Forgotten = Struct.new(:key, :serial, :replacement)
    end
    private_constant :KeyedMembersInternals

    # Included by Layout (and so App and Octagram).
    # `member(key) { ... }` for any Layout node (App, Octagram, Overlay, or a
    # Layout-only root).
    # `partition` re-runs on every resize, resume and repartition, and the
    # repartition diff compares nodes by identity, so a Member (Sigil or
    # Octagram) built inline is unmounted and replaced each pass, losing typed
    # text, cursor, focus and timers. This keeps one instance per key per
    # Layout node instead, until the node forgets the key.
    module KeyedMembers
      # Counts every forget, so a pass clears only what was forgotten before
      # it started: a forget from a callback during the pass is for the
      # deferred pass it asks for (see Layout#repartition_pass).
      @forget_serial = 0

      class << self
        attr_reader :forget_serial

        def next_forget_serial = @forget_serial += 1
      end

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

        built = @thaum_members[key] = yield
        @thaum_forgotten_members&.each_value do |record|
          record.replacement ||= built if record.key.eql?(key)
        end
        built
      end

      # Drop the Member kept under `key`, so the next pass builds a fresh
      # one. Returns the dropped instance, or nil. It does not repartition:
      # the old Member stays mounted until the next `repartition`, which
      # unmounts it. If the dropped Member is a Sigil holding focus then, and
      # this node's pass builds a focusable Sigil under the same key, focus
      # goes to the new one (ADR 0010).
      def forget(key)
        dropped = @thaum_members&.delete(key)
        return unless dropped

        thaum_forgotten_members[dropped] = KeyedMembersInternals::Forgotten.new(key, KeyedMembers.next_forget_serial)
        dropped
      end

      public

      # Framework-internal, for focus repair (ADR 0010): the first instance
      # built under the key `dropped` was forgotten from, after the forget;
      # nil when `dropped` wasn't forgotten by this node since its last
      # partition pass, or the key isn't built again. Kept even when a
      # callback forgets that instance too before repair reads it.
      def thaum_rebuilt_member(dropped) = @thaum_forgotten_members&.[](dropped)&.replacement

      # Framework-internal: called once this node's partition pass, and the
      # focus repair after it, are done; what it forgot before the pass
      # started (up to forget serial `through`) counts no more.
      def thaum_clear_forgotten_members(through:)
        @thaum_forgotten_members&.delete_if { |_dropped, record| record.serial <= through }
      end

      private

      def thaum_forgotten_members = (@thaum_forgotten_members ||= {}.compare_by_identity)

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
