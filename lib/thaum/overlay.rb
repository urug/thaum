# frozen_string_literal: true

module Thaum
  # Overlay's constants, kept out of it: a constant inside an included
  # mixin would hide a user's top-level constant of the same name. See
  # test/test_mixin_constants.rb.
  module OverlayInternals
    # press: values backdrop takes.
    BACKDROP_PRESSES = %i[block dismiss pass dismiss_and_pass].freeze
    # style: values backdrop takes.
    BACKDROP_STYLES = [nil, :dim].freeze
    # The sizing options a region takes, which backdrop takes too.
    BACKDROP_SIZES = %i[width height min max].freeze
  end
  private_constant :OverlayInternals

  # A layer above the App's tree. An overlay is laid out like the App: it is
  # handed the whole screen and its `partition` places Sigils in regions.
  # Wherever it places nothing, the layer below shows through. It is the
  # root of its own tree, with its own leaf index, so its Sigils are not
  # part of the App's.
  #
  # An overlay is an Octagram, so it has the same handlers, `render` hook
  # and lifecycle callbacks.
  module Overlay
    include Octagram

    # Octagram's `included` ran for this module, not for its includers, so
    # this one extends them with Mappings.
    def self.included(base)
      base.extend(Concerns::Mappings) if base.is_a?(Class)
    end

    # An overlay is the root of its own tree.
    def thaum_root = self

    # Raw input its Sigils leave unhandled ends here: it never reaches the
    # opener or the App, so the App's shortcuts do not fire under a
    # dialog. Override to handle it; call emit to pass it on deliberately.
    # A key passed on goes to the opener first (its key_mapping, then its
    # on_key), then up its chain: emitting Enter from a dialog a Button summoned presses that
    # Button again, so pass on only the keys the opener should see.
    # Other events still bubble on (Octagram#on_event).
    #
    # A plain Escape that gets this far dismisses the overlay; a
    # key_mapping that does not bind Escape leaves that alone. An on_key
    # override keeps that by calling super for the keys it does not handle,
    # and keeps the overlay open on Escape by handling Escape itself.
    def on_key(event)
      dismiss if event.key == :escape && !event.ctrl? && !event.alt? && !event.shift?
    end

    def on_mouse(event); end
    def on_paste(event); end

    # Framework-internal: Tab cycles focus here, before key_mapping and
    # on_key, while this overlay holds the keyboard, as it does at the App.
    # A Tab passed on by an overlay this one summoned has already moved
    # focus there.
    def thaum_dispatch_from_child(event)
      app = thaum_app
      if app && event.is_a?(KeyEvent) && event.key == :tab && app.thaum_keyboard_root.equal?(self)
        Thaum.safe_invoke("App#thaum_handle_tab_cycle") { app.thaum_handle_tab_cycle(event) }
      end
      super
    end

    # Whether the overlay takes the keyboard when it opens. By default it
    # does when it holds a focusable Sigil; override to return false for
    # an overlay that shows focusable Sigils but leaves the keys below it,
    # such as an autocomplete list.
    def focusable? = (thaum_leaf_sigils || []).any?(&:focusable?)

    # The Sigil focused when the overlay takes the keyboard. Defaults to
    # the first focusable Sigil, as on the App.
    def initial_focus = (thaum_leaf_sigils || []).find(&:focusable?)

    # End the overlay without a value: it leaves the stack, and the
    # on.dismiss handler given to summon runs. Does nothing if it is not
    # open. Anything may dismiss an overlay; only the overlay concludes
    # itself (see conclude).
    def dismiss
      thaum_app&.thaum_end_overlay(self, :dismiss)
      nil
    end

    # Framework-internal: the press: of the backdrop at (x, y), or nil
    # when there is none there.
    def thaum_backdrop_press_at(x:, y:)
      found = (@thaum_backdrops || []).find { |rect, _| Runtime::HitTest.point_in_rect?(x:, y:, rect:) }
      found && found[1]
    end

    # Framework-internal: the rects of the backdrops the last partition
    # laid out with style: :dim.
    def thaum_dim_rects = (@thaum_backdrops || []).filter_map { |rect, _, style| rect if style == :dim }

    # Framework-internal: the backdrops and anchors are recorded afresh by
    # each partition, and a partition that raises keeps the previous ones,
    # as it keeps the previous layout. It does take its anchors' current
    # rects, so a move it failed to follow is not tried again until the
    # anchor moves again.
    def thaum_run_partition(rect:, collector: nil)
      @thaum_backdrops_next = []
      @thaum_anchors_next = []
      result = super
      @thaum_backdrops = @thaum_backdrops_next
      @thaum_anchors = @thaum_anchors_next
      result
    rescue StandardError
      @thaum_anchors = @thaum_anchors&.map { |node, _| [node, node.rect] }
      raise
    ensure
      @thaum_backdrops_next = nil
      @thaum_anchors_next = nil
    end

    # Framework-internal: the nodes the last partition placed content next
    # to (below, above, beside), not counting Rect anchors.
    def thaum_anchor_nodes = (@thaum_anchors || []).map(&:first)

    # Framework-internal: whether an anchor node has left its tree.
    def thaum_anchor_gone? = thaum_anchor_nodes.any? { |node| node.thaum_root.nil? }

    # Framework-internal: whether an anchor node has moved or changed size
    # since the last partition placed content next to it.
    def thaum_anchor_moved? = (@thaum_anchors || []).any? { |node, rect| node.rect != rect }

    private

    # End the overlay with `value`: it leaves the stack, and the
    # on.conclude handler given to summon runs with `value`. Does nothing
    # if it is not open. Private: the value comes from what the user did
    # in the overlay, so only the overlay concludes itself, from its own
    # methods (key_mapping and event_mapping targets included). Code
    # outside that wants it gone dismisses it and acts on the result.
    def conclude(value)
      thaum_app&.thaum_end_overlay(self, :conclude, value)
      nil
    end

    # In a partition: lay the block out in a width x height region in the
    # middle of the screen, with a backdrop on every side carrying press:.
    # The block is a region's block: it returns a Sigil or Octagram, or
    # lays out with vertical/horizontal. Sizes are a region's (Integer,
    # "N%", :fill); one larger than the screen is laid out at the screen's
    # size rather than running off its edge.
    def centered(width:, height:, press: :block, style: nil, &content)
      screen = @rect
      thaum_scaffold(content) do |member|
        vertical do
          backdrop(height: :fill, press:, style:)
          region(height:, max: screen.height) do
            horizontal do
              backdrop(width: :fill, press:, style:)
              region(width:, max: screen.width, &member)
              backdrop(width: :fill, press:, style:)
            end
          end
          backdrop(height: :fill, press:, style:)
        end
      end
    end

    # In a partition: lay the block out in a width x height region just
    # below `anchor`, from its left edge, with a backdrop all around
    # carrying press:. The anchor is a Sigil, an Octagram or a Rect (for a
    # row that is not a Sigil). When there is less room below than height
    # and more above, the block goes above instead. It is shifted left to
    # stay on screen, and cut to the room there is. Sizes are Integers.
    # The placement is worked out again whenever the overlay is laid out.
    def below(anchor, width:, height:, press: :dismiss_and_pass, style: nil, &)
      thaum_anchor_place(:below, anchor, width, height, { press:, style: }, across: :y, after: true, &)
    end

    # As below, but above the anchor, going below when there is less room
    # above and more below.
    def above(anchor, width:, height:, press: :dismiss_and_pass, style: nil, &)
      thaum_anchor_place(:above, anchor, width, height, { press:, style: }, across: :y, after: false, &)
    end

    # As below, but right of the anchor from its top edge, going left when
    # there is less room right and more left, and shifted up to stay on
    # screen.
    def beside(anchor, width:, height:, press: :dismiss_and_pass, style: nil, &)
      thaum_anchor_place(:beside, anchor, width, height, { press:, style: }, across: :x, after: true, &)
    end

    # below, above and beside: the block is placed off the anchor's edge
    # on the `across` axis (after it, or before it), and along that edge
    # on the other axis.
    def thaum_anchor_place(helper, anchor, width, height, around, across:, after:, &content)
      a = thaum_anchor_rect(helper, anchor, width:, height:)
      @thaum_anchors_next&.<< [anchor, a] unless anchor.is_a?(Rect)
      left, width = thaum_anchor_span(a.x, a.width, @rect.x, @rect.width, width, off: across == :x, after:)
      top, height = thaum_anchor_span(a.y, a.height, @rect.y, @rect.height, height, off: across == :y, after:)
      thaum_place(left, top, width, height, around, &content)
    end

    # One axis of the placement, as [start, size]: off the anchor's edge
    # (off:) or along it.
    def thaum_anchor_span(start, length, low, extent, size, off:, after:)
      high = low + extent
      return thaum_anchored_side(start, start + length, low, high, size, after:) if off

      thaum_anchored_along(start, size, low, high)
    end

    # The anchor's Rect, after checking it and the sizes.
    def thaum_anchor_rect(helper, anchor, **sizes)
      rect = anchor.is_a?(Rect) ? anchor : (anchor.rect if anchor.respond_to?(:rect))
      raise LayoutError, "#{helper}(#{anchor.inspect}) needs a Sigil, Octagram or Rect" unless rect.is_a?(Rect)

      sizes.each do |key, size|
        raise LayoutError, "#{helper}(#{key}: #{size.inspect}) takes an Integer" unless size.is_a?(Integer)
      end
      rect
    end

    # Where the block starts off the anchor's edge, and its cut size: after
    # the anchor (from finish) or before it (ending at start), between low
    # and high. The preferred side unless it lacks room the other has more
    # of. An anchor that starts past the far edge counts as at it, so the
    # block goes before it, on screen; one before the near edge is pulled
    # on screen by the layout.
    def thaum_anchored_side(start, finish, low, high, size, after:)
      start = [start, high].min
      room_after  = high - finish
      room_before = start - low
      own, other = after ? [room_after, room_before] : [room_before, room_after]
      after = !after if own < size && other > own
      size = [size, after ? room_after : room_before].min
      [after ? finish : start - size, size]
    end

    # Where the block starts along the anchor's edge, shifted to stay
    # between low and high, and its size cut to fit there.
    def thaum_anchored_along(start, size, low, high)
      size = [size, high - low].min
      [start.clamp(low, high - size), size]
    end

    # The block at (left, top), width x height, backdrop everywhere else.
    def thaum_place(left, top, width, height, around, &content)
      screen = @rect
      thaum_scaffold(content) do |member|
        vertical do
          backdrop(height: top - screen.y, **around)
          region(height:) do
            horizontal do
              backdrop(width: left - screen.x, **around)
              region(width:, &member)
              backdrop(width: :fill, **around)
            end
          end
          backdrop(height: :fill, **around)
        end
      end
    end

    # In a partition, beside region: space that holds nothing, where the
    # layer below shows through. Takes a region's sizes (height: in a
    # vertical, width: in a horizontal, min:, max:). press: says what the
    # mouse does there:
    #
    #   :block (the default)  every mouse event is eaten
    #   :dismiss              eaten, and a press dismisses the overlay
    #   :pass                 every mouse event goes to the layer below
    #   :dismiss_and_pass     goes to the layer below, and a press dismisses
    #                         the overlay first
    #
    # style: says how the layer below shows there: nil (the default)
    # untouched, :dim with its cells dimmed.
    def backdrop(press: :block, style: nil, **size)
      unless OverlayInternals::BACKDROP_PRESSES.include?(press)
        raise LayoutError, "backdrop(press: #{press.inspect}) is not supported; " \
                           "use :block, :dismiss, :pass or :dismiss_and_pass"
      end

      unless OverlayInternals::BACKDROP_STYLES.include?(style)
        raise LayoutError, "backdrop(style: #{style.inspect}) is not supported; use :dim or nil"
      end

      unknown = size.keys - OverlayInternals::BACKDROP_SIZES
      raise LayoutError, "backdrop(#{unknown.first}:) is not supported" unless unknown.empty?

      # Nothing in a backdrop to measure.
      content = size.key(:content)
      raise LayoutError, "backdrop(#{content}: :content) is not supported; give it a size" if content

      region(**size) do
        @thaum_backdrops_next << [@rect, press, style]
        nil
      end
    end
  end
end
