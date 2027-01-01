# frozen_string_literal: true

module Thaum
  module Concerns
    # What a node laid out in a Layer has in common: every Sigil and every
    # Octagram, an Overlay included (an Overlay is a Layer's root and an
    # Octagram, so it answers for the Layer it roots). The App is a Layer
    # root and never a member of one, so it doesn't include this. Pairs with
    # Concerns::LayerRoot.
    module LayerMember
      # True while this node's layer (the App, or the open Overlay it is in)
      # holds the keyboard, focused or not. False with no App, out of a tree
      # (unmounted, or in an Overlay that ended), and in the toaster's tree.
      # An Overlay that takes the keyboard holds it before it blurs the
      # covered Sigil and the covered Octagrams hear on_focus_leave, so
      # either hook can tell a cover from a real leave:
      #
      #   def on_blur
      #     return unless in_keyboard_layer? # covered by an Overlay, not leaving
      #     validate
      #   end
      def in_keyboard_layer?
        root = thaum_root
        !!(thaum_app && root && thaum_app.thaum_keyboard_root.equal?(root))
      end
    end
  end
end
