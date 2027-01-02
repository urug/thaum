# frozen_string_literal: true

module Thaum
  module Concerns
    # Decree's constants, kept out of it: it is included in every App, so a
    # constant inside it would hide a user's top-level constant of the same
    # name there. See test/test_mixin_constants.rb.
    module DecreeInternals
      # The keys the decree's :thaum Hash may hold (ADR 0009).
      THAUM_KEYS = %i[theme].freeze
    end
    private_constant :DecreeInternals

    # Included by App.
    #
    # The App's decree and the mount protocol around it.
    # #decree skips a node still awaiting its mount, and thaum_mount_node
    # hands the current decree, if any, to each node right after its
    # on_mount, so a node is not handed a decree before it has mounted. Only App
    # code calls decree, but a node's on_mount can still cause one:
    # it emits, and the App's mapping issues a decree before on_mount
    # returns. That node is past the wait: it gets that decree during
    # on_mount, and thaum_mount_node does not repeat it.
    #
    # Both halves share @decree, @in_on_decree, @awaiting_mount and
    # @mounting. #decree also sets @decree_theme, which App#theme reads.
    # Work that may not run during a delivery (a Codex's turn notices: their
    # emit would raise) waits in thaum_after_decree until the flag clears.
    # Concerns::FocusHandoff#focus also reads @awaiting_mount, to defer
    # on_focus until the Sigil has mounted.
    module Decree
      # Framework-internal, for Codex: run the block once the delivery under
      # way has finished, after every node (overlays' included) has had the
      # decree. Inside a mount batch that is once the batch has finished,
      # so the nodes mounted after this one have had it too. One block per
      # owner; a second call keeps the first.
      def thaum_after_decree(owner, &block)
        (@after_decree ||= {}.compare_by_identity)[owner] ||= block
      end

      # Framework-internal, for Sigil#emit and Octagram#emit: true while a
      # delivery is under way and `node`'s own on_mount is the innermost
      # callback running. A node mounted during a delivery (an on_decree
      # repartitioned it in, or turned a Codex to it) may emit from on_mount;
      # its Event waits for thaum_defer_emit. An emit from any on_decree,
      # including one a node gets while still in its on_mount, still raises.
      def thaum_emit_waits?(node)
        @in_on_decree && @callbacks&.last.equal?(node)
      end

      # Framework-internal: `node` emits `event` once the delivery under way
      # has finished, after the blocks thaum_after_decree holds. Emits wait in
      # order; one from a node that has left the tree by then is dropped.
      def thaum_defer_emit(node, event)
        (@deferred_emits ||= []) << [node, event]
        nil
      end

      # --- Mounting (framework-internal) ---
      #
      # Called by Runtime#start, Layout#repartition_pass and Concerns::OverlayStack.

      # Mount `nodes` inside the block, each through
      # thaum_mount_node. Until its turn a node is skipped by #decree, so a
      # decree issued during an earlier node's on_mount reaches it after its own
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
        run_after_decree
      end

      # Mount `node`, then hand it the current decree, if any — so a node
      # mounted after a decree does not wait for the next decree.
      # A node already handed the current decree during its own on_mount
      # (it emitted and the App's mapping issued a decree) is not handed
      # it again.
      def thaum_mount_node(node)
        @awaiting_mount&.delete(node)
        (@mounting ||= {}.compare_by_identity)[node] = nil
        (@callbacks ||= []).push(node)
        begin
          mounted = Lifecycle.mount(node)
        ensure
          @callbacks.pop
          handed = @mounting.delete(node)
        end
        return unless mounted

        thaum_deliver_decree(node) unless handed.equal?(@decree)
        thaum_focus_after_mount(node) if node.is_a?(Sigil)
      end

      # No-op before the first decree is issued.
      def thaum_deliver_decree(node)
        return unless @decree

        was_in_decree = @in_on_decree
        @in_on_decree = true
        begin
          Thaum.safe_invoke("#{node.class}#on_decree") { in_on_decree_of { node.on_decree(@decree) } }
        ensure
          @in_on_decree = was_in_decree
          run_after_decree
        end
      end

      private

      # Replace the App's decree with `hash` (no merge) and hand it to every
      # mounted node, then ask for a frame. Private: only the App's own code
      # (its on_mount, event_mapping targets, on_event) issues a decree.
      # The snapshot is whole, and a node knows neither the App's other keys
      # nor what another node last pushed, so a node that wants app-wide
      # state changed emits an Event and the App builds the snapshot.
      #
      # One key is Thaum's: :thaum, a Hash of the framework's own settings
      # (ADR 0009). Every other key, a bare :theme included, is the app's.
      # The Hash holds only the keys in DecreeInternals::THAUM_KEYS; under
      # :theme, a registered name or a Theme (ADR 0008). It is checked
      # before anything changes, so a bad one raises ArgumentError here and the
      # last decree stays. A decree that names no theme puts the app back
      # on Themes::DEFAULT. The snapshot keeps the values as given;
      # App#theme returns the Theme.
      def decree(hash)
        theme = thaum_decreed_theme(hash)
        cloned = deep_frozen_copy(hash)
        @decree = cloned
        @decree_theme = theme
        @in_on_decree = true
        begin
          deliver_decree(cloned)
        ensure
          @in_on_decree = false
          run_after_decree
        end
        request_redraw
      end

      def thaum_decreed_theme(hash)
        return unless hash.key?(:thaum)

        settings = hash[:thaum]
        raise ArgumentError, "decree :thaum must be a Hash, got #{settings.class}" unless settings.is_a?(Hash)

        known = DecreeInternals::THAUM_KEYS
        unknown = settings.keys - known
        unless unknown.empty?
          raise ArgumentError, "unknown key #{unknown.first.inspect} under decree :thaum " \
                               "(Thaum's keys are #{known.map(&:inspect).join(', ')})"
        end
        return unless settings.key?(:theme)

        case (value = settings[:theme])
        when Theme then value
        when Symbol then Themes[value]
        else
          raise ArgumentError, "decree thaum: { theme: } must be a registered theme name (Symbol) or a " \
                               "Thaum::Theme, got #{value.class}"
        end
      end

      # An on_decree that repartitions must not reach the nodes it removed,
      # and a node still awaiting its mount (a decree issued during another
      # node's on_mount) waits for thaum_mount_node to deliver the decree.
      #
      # Then each open overlay, bottom first, the overlay before its nodes.
      # A stack change made from an on_decree waits for the delivery to end,
      # so the list cannot change under it. The App counts repartitions
      # inside an overlay, so the walk takes the App's generation.
      def deliver_decree(decree)
        deliver_decree_under(self, decree)
        thaum_overlays.each do |overlay|
          hand_decree(overlay, decree)
          deliver_decree_under(overlay, decree)
        end
      end

      def deliver_decree_under(root, decree)
        Tree.walk_mounted(root, generation_of: self) do |node|
          next unless node.is_a?(Sigil) || node.is_a?(Octagram)

          hand_decree(node, decree) unless @awaiting_mount&.include?(node)
        end
      end

      # Notes what a node still in its on_mount was handed, for
      # thaum_mount_node.
      def hand_decree(node, decree)
        @mounting[node] = decree if @mounting&.key?(node)
        in_on_decree_of { node.on_decree(decree) }
      end

      # Marks an on_decree as the innermost callback, for thaum_emit_waits?.
      def in_on_decree_of
        (@callbacks ||= []).push(:on_decree)
        yield
      ensure
        @callbacks.pop
      end

      # Waits while a delivery or a mount batch is still under way. Taken
      # before it runs, so a block that issues a decree again queues for
      # that delivery rather than this one.
      #
      # Then the waiting emits, oldest first, each after every block queued
      # so far. Only the outermost call sends them: one made while handling
      # another (a block or an emit that issues a decree runs this again)
      # runs the blocks it can and leaves the emits to it, so they go out in
      # the order they were made, never ahead of a block.
      def run_after_decree
        return if @in_on_decree || @mount_batches.to_i.positive?

        return run_after_decree_blocks if @draining

        @draining = true
        begin
          run_after_decree_blocks
          while (node, event = @deferred_emits&.shift)
            # An emit that raises is logged, as it would have been from on_mount.
            Thaum.safe_invoke("#{node.class}#on_mount") { node.emit(event) }
            run_after_decree_blocks
          end
        ensure
          @draining = false
        end
      end

      def run_after_decree_blocks
        pending = @after_decree
        return if pending.nil? || pending.empty?

        @after_decree = nil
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
