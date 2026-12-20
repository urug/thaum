# frozen_string_literal: true

module Thaum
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
  end
end
