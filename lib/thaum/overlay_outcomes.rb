# frozen_string_literal: true

module Thaum
  # The `on` that summon yields: it records what to run when the overlay
  # ends.
  #
  #   summon(ConfirmOverlay.new("Delete?")) do |on|
  #     on.conclude { |yes| delete_file if yes }
  #     on.dismiss  { status("Cancelled") }
  #   end
  #
  # Either handler may be left out; the overlay still ends.
  class OverlayOutcomes
    # Run the block with the value the overlay concludes with.
    def conclude(&block) = @conclude = block

    # Run the block when the overlay is dismissed.
    def dismiss(&block) = @dismiss = block

    # Framework-internal: the handler for :conclude or :dismiss, or nil.
    def thaum_handler(kind) = kind == :conclude ? @conclude : @dismiss
  end
end
