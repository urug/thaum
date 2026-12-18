# frozen_string_literal: true

module Thaum
  module Concerns
    # `sigil(key) { ... }` for any Layout node (App, Octagram, plain Layout).
    # `partition` re-runs on every resize, resume and repartition, and the
    # repartition diff compares nodes by identity, so a Sigil built inline
    # is unmounted and replaced each pass, losing typed text, cursor, focus
    # and timers. This keeps one instance per key per Layout node instead.
    module KeyedSigils
      private

      # The node the block builds the first time this Layout node sees `key`,
      # and that same instance on every later call. Keys compare with `eql?`
      # (`[:row, id]` works) and are scoped to this node: the same key in two
      # Octagrams gives two instances. The block runs once, so change state
      # later through the node's readers and writers (or `rerenders_on`)
      # rather than by expecting the block to re-run. A block that raises
      # caches nothing. A key left out of a pass keeps its instance, so a
      # conditionally shown node comes back with its state; `forget` drops one.
      #
      # Without a block it only looks the key up, so a handler can write
      # `sigil(:name).value`. Looking up a key that isn't built yet (or was
      # forgotten) raises KeyError.
      def sigil(key)
        @thaum_sigils ||= {}
        return @thaum_sigils[key] if @thaum_sigils.key?(key)
        raise KeyError, "sigil(#{key.inspect}) isn't built yet: pass a block the first time" unless block_given?

        @thaum_sigils[key] = yield
      end

      # Drop the instance `sigil(key)` cached, so the next pass builds a
      # fresh one. Returns the dropped instance, or nil. It does not
      # repartition: the old node stays mounted until the next `repartition`,
      # which unmounts it.
      def forget(key) = @thaum_sigils&.delete(key)
    end
  end
end
