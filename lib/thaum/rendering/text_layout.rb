# frozen_string_literal: true

module Thaum
  module Rendering
    # Breaks a string into the lines Canvas#text draws. It needs no Canvas or
    # Buffer, so text can be measured during layout, before anything is
    # painted (Text#content_size). Canvas#text and Canvas#measure both go
    # through here, so what is measured is what is drawn.
    module TextLayout
      module_function

      # wrap: :none keeps the content on one line, so a newline in it is
      # sanitized to a placeholder. Any other wrap mode breaks on newlines
      # and whitespace first, then sanitizes what is left.
      def lines(content:, wrap:, width:)
        return [Glyphs.sanitize(content)] if wrap == :none

        wrap_lines(text: content, width: width)
      end

      # The widest line's display width and the number of lines.
      def measure(content:, wrap:, width:)
        laid_out = lines(content: content.to_s, wrap: wrap, width: width)
        { width: laid_out.map { |line| Glyphs.string_width(line) }.max || 0, height: laid_out.size }
      end

      # The columns Canvas#text draws for content on one line: a String or
      # any other value (drawn with to_s), or an Array of [text, style] runs.
      def width(content)
        runs = content.is_a?(Array) ? content.map(&:first) : [content]
        runs.sum { |text| Glyphs.string_width(Glyphs.sanitize(text.to_s)) }
      end

      # Word wrap: a word wider than width keeps a line of its own, and a
      # width of 0 or less does not wrap at all.
      def wrap_lines(text:, width:)
        text = Glyphs.utf8(text)
        return [text] if width <= 0

        lines = []
        text.each_line(chomp: true) do |para|
          words = para.split.map { |word| Glyphs.sanitize(word) }
          line  = +""
          words.each do |word|
            if line.empty?
              line << word
            elsif Glyphs.string_width(line) + 1 + Glyphs.string_width(word) <= width
              line << " " << word
            else
              lines << line
              line = +word
            end
          end
          lines << line
        end
        lines.empty? ? [""] : lines
      end
      private_class_method :wrap_lines
    end
  end
end
