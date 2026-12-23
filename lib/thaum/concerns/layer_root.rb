# frozen_string_literal: true

module Thaum
  module Concerns
    # What a Layer has in common as the root of its own tree: the App and
    # every Overlay. Not an Octagram trait: the App never is one.
    #
    # Overlay includes this after Octagram, so these methods sit ahead of
    # Octagram's (thaum_root over TreeIndex's accessor, initial_focus over
    # Octagram's focus_order-based one).
    module LayerRoot
      # A layer is the root of its own tree.
      def thaum_root = self

      # The Sigil focused when the layer takes the keyboard (at startup for
      # the App, on opening or getting the keyboard back for an Overlay).
      # Defaults to the first focusable Sigil.
      def initial_focus = (thaum_leaf_sigils || []).find(&:focusable?)

      private

      # Tab cycles focus at the layer holding the keyboard, before its
      # key_mapping and on_key see the event. A Tab passed on with emit by
      # an Overlay this layer summoned has already moved focus there. `app`
      # is the App that cycles focus: the App itself, or an Overlay's
      # thaum_app (nil before it is wired).
      def thaum_cycle_tab(event, app)
        return unless app && event.is_a?(KeyEvent) && event.key == :tab && app.thaum_keyboard_root.equal?(self)

        Thaum.safe_invoke("App#thaum_handle_tab_cycle") { app.thaum_handle_tab_cycle(event) }
      end
    end
  end
end
