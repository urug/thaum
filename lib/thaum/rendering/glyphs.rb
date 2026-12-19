# frozen_string_literal: true

module Thaum
  module Rendering
    # Turns strings into the units a terminal cell grid holds: grapheme
    # clusters, each 1 or 2 columns wide, with no control characters.
    #
    # Every width measurement in thaum goes through here (Thaum.display_width
    # delegates to string_width), and from here through library_width, where
    # the unicode-display_width options are set.
    module Glyphs
      # unicode-display_width 3 otherwise picks an emoji mode from ENV (CI,
      # TERM_PROGRAM, TERM), so the same string could measure differently on a
      # dev machine, in CI, and in a user's terminal. Pinning emoji: false keeps
      # the library's answer for a single cluster stable; width then clamps
      # each cluster to the 1 or 2 columns Canvas actually draws. Ambiguous-
      # width characters are narrow (1), the library default.
      DISPLAY_WIDTH_OPTIONS = { ambiguous: 1, emoji: false }.freeze
      private_constant :DISPLAY_WIDTH_OPTIONS

      # The right half of a wide glyph. Buffer#set writes it; nothing else should.
      CONTINUATION = ""

      # C0 controls, DEL, and C1 controls. Any of these sent raw can move the
      # cursor, clear the screen, or start an escape sequence, so content that
      # contains them (user input, pasted text, file contents) could otherwise
      # inject terminal commands.
      CONTROL = /[\u0000-\u001F\u007F\u0080-\u009F]/

      module_function

      # Replaces each control character with a one-column visible placeholder:
      # C0 → its Control Pictures glyph (\e → "␛", \t → "␉", \n → "␊"),
      # DEL → "␡", C1 → U+FFFD "�". Replacing rather than dropping keeps the
      # content's length honest and makes the stray byte visible to whoever
      # is debugging it.
      #
      # The result is valid UTF-8, or ASCII-only in an ASCII-compatible
      # encoding; see utf8.
      def sanitize(str)
        str = utf8(str)
        return str unless str.match?(CONTROL)

        str.gsub(CONTROL) { |c| placeholder(c.ord) }
      end

      # Returns str as valid UTF-8, with invalid or unmappable bytes replaced
      # by U+FFFD. BINARY is what IO#read(n) and #readpartial return, so its
      # bytes are taken to be UTF-8; any other encoding is transcoded, and one
      # Ruby can't transcode (a dummy encoding such as UTF-7) is treated like
      # BINARY. A string that is already valid UTF-8, or ASCII-only in an
      # ASCII-compatible encoding, is returned as is (keeping its encoding)
      # without allocating: this runs on every string drawn, every frame.
      def utf8(str)
        enc = str.encoding
        if enc == Encoding::UTF_8
          str.valid_encoding? ? str : str.scrub
        elsif str.ascii_only?
          str
        elsif enc == Encoding::BINARY
          bytes_as_utf8(str)
        else
          begin
            str.encode(Encoding::UTF_8, invalid: :replace, undef: :replace)
          rescue Encoding::ConverterNotFoundError
            bytes_as_utf8(str)
          end
        end
      end

      def bytes_as_utf8(str) = str.dup.force_encoding(Encoding::UTF_8).scrub

      def placeholder(ord)
        if ord < 0x20 then (0x2400 + ord).chr(Encoding::UTF_8)
        elsif ord == 0x7F then "␡"
        else "�"
        end
      end

      # Columns one grapheme cluster occupies: 0, 1 or 2. A cluster is drawn
      # as a single glyph, so it is never wider than 2 even when the width
      # library sums its codepoints higher (some unicode-display_width modes
      # measure a ZWJ emoji sequence as the sum of its parts, e.g. 6 for a
      # family).
      def width(cluster)
        return 1 if cluster.ascii_only? && cluster.length == 1

        library_width(cluster).clamp(0, 2)
      end

      def wide?(cluster) = width(cluster) == 2

      # Columns +str+ occupies once drawn. Control characters count as the
      # 1-column placeholders sanitize draws in their place. ASCII, the
      # common case for widget text, skips sanitize and the cluster walk:
      # every ASCII byte, control or not, draws as exactly one column.
      def string_width(str)
        return str.bytesize if str.ascii_only?

        sanitize(str).each_grapheme_cluster.sum { |c| width(c) }
      end

      # The clusters of +str+ (sanitized) that lie wholly within columns
      # start_col...(start_col + max_cols). A wide cluster straddling either
      # edge is dropped rather than split; zero-width clusters are dropped
      # like each_cluster drops them.
      def slice(str, start_col:, max_cols:)
        # Printable ASCII is one byte per column, so a byte slice is exact.
        return str.byteslice(start_col, max_cols) || "" if str.ascii_only? && !str.match?(CONTROL)

        out = +""
        col = 0
        each_cluster(sanitize(str)) do |cluster, w|
          break if col + w > start_col + max_cols

          out << cluster if col >= start_col
          col += w
        end
        out
      end

      # Yields each drawable cluster with its width. Zero-width clusters (a
      # combining mark with no base, a lone ZWJ) have no cell to live in and
      # are skipped.
      def each_cluster(str)
        str.each_grapheme_cluster do |cluster|
          w = width(cluster)
          yield cluster, w if w.positive?
        end
      end

      # The unicode-display_width library's answer for +str+ with the pinned
      # options. Everything else wants width or string_width.
      def library_width(str) = Unicode::DisplayWidth.of(str, **DISPLAY_WIDTH_OPTIONS)
      private_class_method :library_width
    end
  end
end
