# frozen_string_literal: true

module Thaum
  class TextInput
    include Sigil

    SubmittedEvent = Thaum::Event.define(:value)
    ChangedEvent   = Thaum::Event.define(:value)

    # +cursor+ counts grapheme clusters (what the user sees as characters),
    # not codepoints: "👍🏽" is one step for the arrows and one backspace.
    attr_reader :value, :cursor

    # Muted hint drawn while the value is empty; never part of +value+.
    rerenders_on :placeholder

    def initialize(value: "", placeholder: nil)
      @value = value.dup
      @placeholder = placeholder
      @cursor = clusters.length
    end

    def clear
      @value  = +""
      @cursor = 0
    end

    def on_key(event)
      key = event.key
      case key
      when String        then event.ctrl? || event.alt? ? emit(event) : insert(key) # Ctrl/Alt+char is a shortcut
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
      if @value.empty? && @placeholder
        canvas.text(content: @placeholder, fg: theme.muted_fg, bg: theme.input_bg)
      else
        canvas.text(content: visible.join, fg: theme.fg, bg: theme.input_bg)
      end
      canvas.cursor(x: cursor_x, y: 0) if focused?
    end

    private

    def clusters = @value.grapheme_clusters

    # Rebuilds the value from the clusters before the cursor, +text+, and
    # the clusters from +cut+ on, leaving the cursor just after +text+.
    # Text can fuse with its neighbors into one cluster (a combining mark
    # typed before its base, jamo meeting after a backspace); the cursor
    # then moves to the end of that cluster, never before it.
    # Emits ChangedEvent when the value comes out different.
    def splice(text, before:, cut:)
      parts  = clusters
      head   = parts[0...before].join + text
      old    = @value
      @value = head + parts[cut..].join
      @cursor = cluster_index_at(head.length)
      emit ChangedEvent.new(value: @value) unless @value == old
    end

    # Number of clusters that start before codepoint offset +pos+: the
    # cluster index of +pos+, rounded up when +pos+ falls inside a cluster.
    def cluster_index_at(pos)
      start = 0
      clusters.count do |c|
        starts_before = start < pos
        start += c.length
        starts_before
      end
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
