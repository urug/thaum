# frozen_string_literal: true

module Thaum
  # unicode-display_width 3 otherwise picks an emoji mode from ENV (CI,
  # TERM_PROGRAM, TERM), so the same string could measure differently on a
  # dev machine, in CI, and in a user's terminal. Pinning emoji: false keeps
  # the library's answer for a single cluster stable; Rendering::Glyphs then
  # clamps each cluster to the 1 or 2 columns Canvas actually draws.
  # Ambiguous-width characters are narrow (1), the library default.
  DISPLAY_WIDTH_OPTIONS = { ambiguous: 1, emoji: false }.freeze

  # Terminal columns +str+ occupies once Canvas has drawn it: one glyph per
  # grapheme cluster, each 0-2 columns, control characters replaced by
  # 1-column placeholders. Widgets measure through here so their layout
  # agrees with what lands on screen. Internal: not part of the public API.
  def self.display_width(str) = Rendering::Glyphs.string_width(str)

  # The unicode-display_width library's answer for +str+ with thaum's pinned
  # options. Only Rendering::Glyphs should call this; everything else wants
  # display_width.
  def self.library_width(str) = Unicode::DisplayWidth.of(str, **DISPLAY_WIDTH_OPTIONS)
end
