# frozen_string_literal: true

module Thaum
  # unicode-display_width 3 otherwise picks an emoji mode from ENV (CI,
  # TERM_PROGRAM, TERM), so the same string could measure differently on a
  # dev machine, in CI, and in a user's terminal. Canvas paints one codepoint
  # per cell, so whole-string width must equal the sum of per-codepoint
  # widths; emoji sequence handling (VS16, ZWJ, skin tones) would break that.
  # Ambiguous-width characters are narrow (1), the library default.
  DISPLAY_WIDTH_OPTIONS = { ambiguous: 1, emoji: false }.freeze

  # Terminal column width of +str+. Every width measurement in thaum goes
  # through here so the unicode-display_width options are set in one place.
  # Internal: not part of the public API.
  def self.display_width(str) = Unicode::DisplayWidth.of(str, **DISPLAY_WIDTH_OPTIONS)
end
