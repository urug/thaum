# frozen_string_literal: true

module Thaum
  # Overlay's constants, kept out of it: a constant inside an included
  # mixin would hide a user's top-level constant of the same name. See
  # test/test_mixin_constants.rb.
  module OverlayInternals
    # press: values backdrop takes.
    BACKDROP_PRESSES = %i[block dismiss pass dismiss_and_pass].freeze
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

    # An overlay is the root of its own tree.
    def thaum_root = self

    # Raw input its Sigils leave unhandled ends here: it never reaches the
    # opener or the App, so the App's shortcuts do not fire under a
    # dialog. Override to handle it; call emit to pass it on deliberately.
    # Other events still bubble on (Octagram#on_event).
    #
    # A plain Escape that gets this far dismisses the overlay. An on_key
    # override keeps that by calling super for the keys it does not handle,
    # and keeps the overlay open on Escape by handling Escape itself.
    def on_key(event)
      dismiss if event.key == :escape && !event.ctrl? && !event.alt? && !event.shift?
    end

    def on_mouse(event); end
    def on_paste(event); end

    # Framework-internal: Tab cycles focus here, before on_key, while this
    # overlay holds the keyboard, as it does at the App. A Tab passed on by
    # an overlay this one summoned has already moved focus there.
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

    # End the overlay with `value`: it closes, and the on.conclude handler
    # given to summon runs with `value`. Does nothing if it is not open.
    def conclude(value)
      thaum_app&.thaum_end_overlay(self, :conclude, value)
      nil
    end

    # End the overlay without a value: it closes, and the on.dismiss
    # handler given to summon runs. Does nothing if it is not open.
    def dismiss
      thaum_app&.thaum_end_overlay(self, :dismiss)
      nil
    end

    # Framework-internal: the press: of the backdrop at (x, y), or nil
    # when there is none there.
    def thaum_backdrop_press_at(x:, y:)
      found = (@thaum_backdrops || []).find { |rect, _| Runtime::HitTest.point_in_rect?(x:, y:, rect:) }
      found&.last
    end

    # Framework-internal: the backdrops are recorded afresh by each
    # partition, and a partition that raises keeps the previous ones, as
    # it keeps the previous layout.
    def thaum_run_partition(rect:, collector: nil)
      @thaum_backdrops_next = []
      result = super
      @thaum_backdrops = @thaum_backdrops_next
      result
    ensure
      @thaum_backdrops_next = nil
    end

    private

    # In a partition: lay the block out in a width x height region in the
    # middle of the screen, with a backdrop on every side carrying press:.
    # The block is a region's block: it returns a Sigil or Octagram, or
    # lays out with vertical/horizontal. Sizes are a region's (Integer,
    # "N%", :fill); one larger than the screen is laid out at the screen's
    # size rather than running off its edge.
    def centered(width:, height:, press: :block, &content)
      screen = @rect
      vertical do
        backdrop(height: :fill, press:)
        region(height:, max: screen.height) do
          horizontal do
            backdrop(width: :fill, press:)
            region(width:, max: screen.width, &content)
            backdrop(width: :fill, press:)
          end
        end
        backdrop(height: :fill, press:)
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
    def backdrop(press: :block, **size)
      unless OverlayInternals::BACKDROP_PRESSES.include?(press)
        raise LayoutError, "backdrop(press: #{press.inspect}) is not supported; " \
                           "use :block, :dismiss, :pass or :dismiss_and_pass"
      end

      unknown = size.keys - OverlayInternals::BACKDROP_SIZES
      raise LayoutError, "backdrop(#{unknown.first}:) is not supported" unless unknown.empty?

      region(**size) do
        @thaum_backdrops_next << [@rect, press]
        nil
      end
    end
  end
end
