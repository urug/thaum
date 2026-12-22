# frozen_string_literal: true

module Thaum
  module Concerns
    # Included by Sigil and Octagram (and so by Overlay). The App has its own
    # summon (Concerns::OverlayStack).
    module Summoner
      # Summon `overlay` with this node as its opener: events the overlay
      # passes on bubble here, and then up this node's own chain. Takes the
      # same block as App#summon and returns the overlay. A node that is not
      # in a tree summons nothing.
      def summon(overlay, &)
        app = thaum_app
        unless app
          Thaum.warn_internal("summon from #{self.class}, which is not in a tree: " \
                              "#{overlay.class} was not opened", level: :warn)
          return overlay
        end

        app.thaum_summon(overlay, opener: self, &)
      end
    end
  end
end
