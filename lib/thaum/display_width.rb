# frozen_string_literal: true

module Thaum
  # Terminal column width of +str+. Every width measurement in thaum goes
  # through here so the unicode-display_width options are set in one place.
  # Internal: not part of the public API.
  def self.display_width(str) = Unicode::DisplayWidth.of(str)
end
