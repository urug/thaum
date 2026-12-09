# frozen_string_literal: true

module Thaum
  class TextInput
    include Sigil

    SubmittedEvent = Thaum::Event.define(:value)

    # +cursor+ counts grapheme clusters (what the user sees as characters),
    # not codepoints: "👍🏽" is one step for the arrows and one backspace.
    attr_reader :value, :cursor

    def initialize(value: "")
      @value  = value.dup
      @cursor = clusters.length
    end

    def clear
      @value  = +""
      @cursor = 0
    end

    def on_key(event)
      key = event.key
      case key
      when String        then insert(key) unless event.ctrl? || event.alt?
      when :backspace    then backspace
      when :delete       then delete_forward
      when :left         then @cursor = [@cursor - 1, 0].max
      when :right        then @cursor = [@cursor + 1, clusters.length].min
      when :home         then @cursor = 0
      when :end          then @cursor = clusters.length
      when :enter        then emit SubmittedEvent.new(value: @value)
      else                    emit event
      end
    end

    # Single-line input: line breaks (CRLF, CR, LF) collapse to one space per
    # run, tabs become a space, and every other control character (C0, DEL,
    # ESC) is dropped. The paste is consumed, not bubbled.
    def on_paste(event)
      text = event.text.gsub(/[\r\n]+/, " ").tr("\t", " ").gsub(/[[:cntrl:]]/, "")
      insert(text) unless text.empty?
    end

    def render(canvas:, theme:)
      offset   = scroll_offset(canvas.width)
      visible  = clusters[offset..] || []
      cursor_x = Thaum.display_width(visible.take(@cursor - offset).join)
      canvas.fill(bg: theme.input_bg)
      canvas.text(content: visible.join, fg: theme.fg, bg: theme.input_bg)
      canvas.cursor(x: cursor_x, y: 0) if focused?
    end

    private

    def clusters = @value.grapheme_clusters

    # Rebuilds the value from the clusters before the cursor, +text+, and
    # the clusters from +cut+ on, leaving the cursor just after +text+.
    # Text that fuses with its neighbors (a lone skin-tone modifier, a ZWJ)
    # just forms a new cluster; the cursor lands on the nearest boundary.
    def splice(text, before:, cut:)
      parts  = clusters
      suffix = parts[cut..].join
      @value = parts[0...before].join + text + suffix
      @cursor = [clusters.length - suffix.grapheme_clusters.length, 0].max
    end

    def insert(text) = splice(text, before: @cursor, cut: @cursor)

    def backspace
      return if @cursor.zero?

      splice("", before: @cursor - 1, cut: @cursor)
    end

    def delete_forward
      return if @cursor >= clusters.length

      splice("", before: @cursor, cut: @cursor + 1)
    end

    # Index of the first visible cluster. Keeps the cursor inside the window,
    # measured in drawn columns so wide clusters (CJK, emoji, ZWJ sequences)
    # scroll correctly. When the prefix fits, no scroll. Otherwise drop
    # leading clusters until the cursor sits at column width-1.
    def scroll_offset(width)
      before = clusters.take(@cursor)
      cols   = Thaum.display_width(before.join)
      return 0 if cols < width

      offset = 0
      while cols > width - 1 && offset < @cursor
        cols -= Thaum.display_width(before[offset])
        offset += 1
      end
      offset
    end
  end
end
