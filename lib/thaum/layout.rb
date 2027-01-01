# frozen_string_literal: true

module Thaum
  module Layout
    include Concerns::TreeIndex
    include Concerns::RepartitionGuard
    include Concerns::KeyedMembers
    include Concerns::FocusTree

    attr_reader :rect

    # The partition tree's bookkeeping, spelled out rather than
    # attr_reader'd so the methods carry the thaum_ prefix while the
    # instance variables keep their names.
    def thaum_leaf_sigils = @leaf_sigils
    def thaum_subtree_leaves = @subtree_leaves
    def thaum_child_layouts = @child_layouts
    def thaum_subtree_children = @subtree_children

    # The shape of the last partition: the Sigils, Octagrams and nested
    # PartitionShapes placed at the top level, in order ([] before the first
    # partition). Octagrams are leaves here; each holds its own shape.
    def thaum_partition_shape = @thaum_partition_shape || []

    # Called by the run loop (or repartition) to assign geometry and walk the partition tree.
    # Returns the flat list of leaf Sigils in render order. If `partition`
    # raises, this node's previous tree and rect are restored before the
    # exception propagates.
    def thaum_run_partition(rect:, collector: nil)
      previous = [@rect, @leaf_sigils, @child_layouts, @subtree_children, @subtree_leaves, @thaum_partition_shape]
      @rect = rect
      collector ||= []
      start = collector.size
      @leaf_sigils     = collector
      @child_layouts   = []
      @subtree_children = []
      @thaum_partition_shape = @thaum_shape_into = []
      # An Octagram may inset the rect its children partition into so its
      # render hook (border, padding) survives. A Layout without
      # partition_inset (the App, or a Layout-only root) passes through.
      @rect = thaum_inset_for_partition(rect)
      partition
      @rect = rect
      @subtree_leaves = collector[start..] || []
      collector
    rescue StandardError
      @rect, @leaf_sigils, @child_layouts, @subtree_children, @subtree_leaves, @thaum_partition_shape = previous
      raise
    ensure
      @thaum_shape_into = nil
    end

    # Override on Octagram (or any Layout) to inset the rect that this
    # node's children partition into. Defaults to identity.
    def thaum_inset_for_partition(rect)
      return rect unless respond_to?(:partition_inset)

      inset = partition_inset || {}
      Rect.new(
        x:      rect.x + (inset[:left]   || 0),
        y:      rect.y + (inset[:top]    || 0),
        width:  [rect.width  - (inset[:left] || 0) - (inset[:right]  || 0), 0].max,
        height: [rect.height - (inset[:top]  || 0) - (inset[:bottom] || 0), 0].max
      )
    end

    # Re-run partition for this subtree in its current rect. `rect:` is for
    # the App root only (the run loop passes the new terminal size on resize
    # and resume); a nested node's rect is allocated by its parent.
    # A raising `partition` is logged and leaves the previous tree, rect and
    # focus in place. Lifecycle callbacks are isolated so one raising Sigil
    # cannot skip the wiring, mounts and refocus of the rest.
    # Nested requests are deferred (see RepartitionGuard). A removed
    # Octagram is detached, so repartitioning it does nothing.
    def repartition(rect: nil)
      target = rect || @rect
      # A detached Octagram's subtree is already unmounted (see Lifecycle.detach).
      return if target.nil? || (is_a?(Octagram) && @thaum_mounted == false)

      app = thaum_repartition_app

      # A deferred request keeps only an explicit rect: @rect is read when it runs.
      (app || self).serialize_repartition(self, rect) { repartition_pass(app, target) }
    end

    # Walk the subtree top-down, wiring each leaf Sigil and each Octagram.
    # Leaves and Octagrams get _handler_parent set to the innermost
    # enclosing Octagram (or the App when there is none). Every node gets
    # `root` as its thaum_root. A region holds only Sigils and Octagrams
    # (thaum_check_member raises for anything else, ADR 0001).
    def thaum_wire_handler_parents(handler_parent:, app:, root:)
      (@subtree_children || []).each do |child|
        case child
        when Sigil
          child.thaum_handler_parent = handler_parent
          child.thaum_app            = app
          child.thaum_root           = root
        when Octagram
          child.thaum_handler_parent = handler_parent
          child.thaum_app            = app
          child.thaum_root           = root
          child.thaum_wire_handler_parents(handler_parent: child, app:, root:)
        end
      end
    end

    # Override to specify the layout. Must call horizontal/vertical.
    def partition; end

    private

    def repartition_pass(app, rect)
      # @subtree_leaves, not @leaf_sigils: on a nested node @leaf_sigils is
      # the App's whole shared list, so diffing it would treat leaves
      # outside this subtree as removed.
      old_leaves    = @subtree_leaves || []
      old_octagrams = thaum_collect_octagrams
      # The App serializes every repartition and delivers the decree; the root
      # (the App, or the overlay this subtree is in) owns the leaf index,
      # decides what is still in the tree, and is what focus repair and the
      # checks below run over.
      root = thaum_root || app
      # Focus repair needs the pre-change order to find a removed Sigil's neighbor.
      order_before  = app ? root.thaum_effective_focus_order : []
      # ...and the Octagrams around the focused Sigil, whose handler parents
      # are cleared if it is detached.
      enclosing     = app ? app.thaum_enclosing_octagrams(root:) : {}
      # What was forgotten before now is for this pass (ADR 0010).
      forgot_before = Concerns::KeyedMembers.forget_serial

      new_leaves    = thaum_partition_or_restore(rect)
      return false unless new_leaves

      new_octagrams = thaum_collect_octagrams
      # Splice the new subtree into the root's leaf list (focus, hit-testing
      # and ancestors' focus_order validation read it).
      root.thaum_reindex_leaves if root && !root.equal?(self)

      removed_leaves, removed_octagrams = thaum_left_tree(root, old_leaves - new_leaves, old_octagrams - new_octagrams)
      # Leaves first, then Octagrams inner before outer (reverse pre-order).
      removed = removed_leaves + removed_octagrams.reverse

      # Blur a removed focused Sigil, and end focus in each removed Octagram
      # containing it, before they unmount; refocus after mounts.
      lost = app&.thaum_release_focus(removed: removed_leaves, removed_octagrams:)

      # Fire on_unmount for removed Sigils and Octagrams (a removed
      # Octagram's descendants included), cancel their timers and reset
      # pointer state even when on_unmount raised, and detach them as
      # ending an overlay does.
      removed.each { |node| Lifecycle.detach(node) }

      # Rewire handler parents across the (possibly restructured) subtree so
      # newly-added Octagrams and Sigils see the right chain BEFORE on_mount.
      thaum_wire_handler_parents(handler_parent: self, app: app, root: thaum_root) if app

      # Fire on_mount for newly-added Octagrams, then Sigils; each then
      # receives the App's current decree, if any.
      added = (new_octagrams - old_octagrams) + (new_leaves - old_leaves)
      if app
        app.thaum_awaiting_mount(added) { added.each { |node| app.thaum_mount_node(node) } }
      else
        added.each { |node| Lifecycle.mount(node) }
      end

      # Focus repair returns the FocusOrderError of an initial_focus that
      # broke its contract, raised below once the checks have run; anything
      # repair raises is logged.
      bad_initial_focus = Thaum.safe_invoke("App#thaum_refocus") do
        app&.thaum_refocus(lost:, removed: removed_leaves, order_before:, enclosing:, root:)
      end

      # Every Layout in this subtree has partitioned, and focus repair has
      # read what each forgot before the pass (ADR 0010): those keys count
      # no more. A forget from a callback during the pass is kept for the
      # deferred pass it asked for.
      thaum_clear_forgotten_members(through: forgot_before)
      Tree.walk(self) do |node|
        node.thaum_clear_forgotten_members(through: forgot_before) if node.respond_to?(:thaum_clear_forgotten_members)
      end

      # Re-validate focus_order after structural change, from the root when
      # known: an ancestor's focus_order covers this subtree too.
      (root || self).thaum_validate_focus_order_tree
      Panel::JoinCheck.validate(root || self)
      raise bad_initial_focus if bad_initial_focus

      true
    end

    # gap: cells left empty between each pair of regions; align: where
    # the regions sit when they leave part of the axis unused (see
    # Split.rects).
    def horizontal(gap: 0, align: :left, &) = divide_axis(:cols, gap:, align:, &)
    def vertical(gap: 0, align: :top, &)    = divide_axis(:rows, gap:, align:, &)

    # padding: insets the region's child from the edges of its slot; the
    # cells between are left to whatever painted below (see Split.pad).
    def region(**opts, &child_block) = @divide_frame << { opts: opts, block: child_block }

    def divide_axis(axis, gap:, align:, &block)
      if @thaum_measuring
        raise LayoutError, "a region sized :content needs a block that returns a Sigil or Octagram, " \
                           "not one that lays out with vertical or horizontal"
      end

      parent_rect = @rect
      saved_frame = @divide_frame
      @divide_frame = []
      outer = @thaum_shape_into
      regions = thaum_record_split(axis)

      block.call

      specs = @divide_frame
      @divide_frame = saved_frame

      validate_axis_kwargs(axis: axis, specs: specs)
      specs.each { |spec| thaum_measure_region(spec, parent_rect) if spec[:opts].value?(:content) }

      Split.rects(parent: parent_rect, axis: axis, specs: specs, gap: gap, align: align).each_with_index do |slot, i|
        # The block reads @rect when it lays out with vertical/horizontal itself.
        inner = @rect = thaum_padded(slot, specs[i][:opts])
        @thaum_shape_into = regions ? (regions << []).last : outer
        child = specs[i].key?(:node) ? specs[i][:node] : specs[i][:block].call
        place_child(child: child, rect: inner)
      end

      @thaum_shape_into = outer
      @rect = parent_rect
    end

    # Opens a split in the shape being recorded and returns its regions
    # Array, or nil inside thaum_scaffold, where the split is scaffolding
    # and what it places goes straight into the enclosing collection.
    def thaum_record_split(axis)
      return if @thaum_scaffolding

      regions = []
      @thaum_shape_into << PartitionShape.new(axis:, regions:)
      regions
    end

    # Runs a block that lays out the scaffolding around some content (the
    # backdrops of an overlay's centered, below, ...) so the shape holds only
    # the content. The splits in the scaffolding are not recorded; `content`
    # is a region's block, and what it places or lays out is.
    def thaum_scaffold(content)
      saved = @thaum_scaffolding
      @thaum_scaffolding = true
      yield(lambda do
        @thaum_scaffolding = saved
        begin
          content.call
        ensure
          @thaum_scaffolding = true
        end
      end)
    ensure
      @thaum_scaffolding = saved
    end

    # A :content region's block runs before the split is sized, once, to
    # get its node. The node's content_size, if it has one, is offered the
    # parent inside the region's padding and answers { width:, height: };
    # the padding is added back to what it wants.
    def thaum_measure_region(spec, parent_rect)
      spec[:node] = thaum_content_node(spec)
      return unless spec[:node].respond_to?(:content_size)

      room = thaum_padded(parent_rect, spec[:opts])
      want = spec[:node].content_size(width: room.width, height: room.height)
      thaum_check_content_size(spec[:node], want)
      spec[:content] = {
        width:  want[:width]  && (want[:width]  + parent_rect.width  - room.width),
        height: want[:height] && (want[:height] + parent_rect.height - room.height)
      }
    end

    def thaum_content_node(spec)
      @thaum_measuring = true
      spec[:block].call
    ensure
      @thaum_measuring = false
    end

    def thaum_check_content_size(node, want)
      return if want.is_a?(Hash) && want.values_at(:width, :height).all? { |v| v.nil? || (v.is_a?(Integer) && v >= 0) }

      raise LayoutError, "#{node.class}#content_size must return { width:, height: } with non-negative " \
                         "Integers or nil, got #{want.inspect}"
    end

    # A region's slot inside its padding: (see Split.pad).
    def thaum_padded(slot, opts)
      opts.key?(:padding) ? Split.pad(rect: slot, padding: opts[:padding]) : slot
    end

    def validate_axis_kwargs(axis:, specs:)
      expected, forbidden = axis == :cols ? %i[width height] : %i[height width]
      specs.each do |spec|
        # The cross axis takes only :content (see Split.rects).
        next unless spec[:opts].key?(forbidden) && spec[:opts][forbidden] != :content

        direction = axis == :cols ? "horizontal" : "vertical"
        raise LayoutError,
              "region(#{forbidden}:) is invalid inside #{direction} — use #{expected}: instead"
      end
    end

    def place_child(child:, rect:)
      @subtree_children ||= []
      thaum_check_member(child)
      reject_second_placement(child)
      if child.is_a?(Sigil)
        child.rect = rect
        @leaf_sigils << child
        @subtree_children << child
        @thaum_shape_into << child
      elsif child.respond_to?(:thaum_run_partition)
        @child_layouts << child
        @subtree_children << child
        @thaum_shape_into << child
        child.thaum_run_partition(rect: rect, collector: @leaf_sigils)
      end
    end

    # A region holds a Member: a Sigil or an Octagram. An Overlay is its own
    # layer, summoned; an App is the root of its own tree; and a
    # class that includes Layout without Octagram is not a Member. Placing
    # any of them raises.
    def thaum_check_member(child)
      if child.is_a?(Overlay)
        raise LayoutError, "#{child.class} is an Overlay and can't be placed in a region; " \
                           "summon it instead"
      end
      raise LayoutError, "#{child.class} is an App and can't be placed in a region" if child.is_a?(App)
      return unless child.is_a?(Layout) && !child.is_a?(Octagram)

      raise LayoutError, "#{child.class} includes Thaum::Layout without Thaum::Octagram, so it can't be " \
                         "placed in a region; include Thaum::Octagram to group Members into one"
    end

    # Used by repartition to wire new sigils to the app.
    # overridden in App
    def thaum_app_ref = nil
  end
end
