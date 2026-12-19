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
  end
end
