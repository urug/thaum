# frozen_string_literal: true

module Thaum
  class TextInput
    include Sigil

    # Body of an event whose value a masked field hides: built with
    # +masked: true+, it keeps +value+ (and +to_h+) as they are but shows
    # "[masked]" in inspect, to_s and pp, so App#on_event's "unhandled
    # event" warning and a stray +p event+ don't print a password.
    MASKABLE_VALUE = proc do
      def initialize(value:, masked: false)
        @masked = masked
        super(value:)
      end

      def masked? = @masked
      def inspect = masked? ? "#<data #{self.class.name} value=[masked]>" : super
      def to_s = inspect
      def pretty_print(pp) = masked? ? pp.text(inspect) : super
      def with(**changes) = self.class.new(**to_h, **changes, masked: masked?)
    end
    private_constant :MASKABLE_VALUE

    SubmittedEvent = Thaum::Event.define(:value, &MASKABLE_VALUE)
    ChangedEvent   = Thaum::Event.define(:value, &MASKABLE_VALUE)

    # +cursor+ counts grapheme clusters (what the user sees as characters),
    # not codepoints: "👍🏽" is one step for the arrows and one backspace.
    attr_reader :value, :cursor

    # Muted hint drawn while the value is empty; never part of +value+.
    rerenders_on :placeholder

    # Password mode: a single-column character drawn once per grapheme
    # cluster in place of the value, or nil to show the value. +value+
    # still returns the real text; inspect and the events this field emits
    # show "[masked]" instead.
    attr_reader :mask

    # Guards on what typing and pasting may add; a value the program sets
    # (new, clear) is left as it is. +accept+ is a Regexp, or anything that
    # responds to call, tested against each grapheme cluster: a typed
    # character it rejects is ignored, and a paste loses the clusters it
    # rejects. +max_length+ caps the value at that many grapheme clusters;
    # a paste is cut to fit.
    attr_reader :accept, :max_length

    def initialize(value: "", placeholder: nil, mask: nil, accept: nil, max_length: nil, validate: nil)
      @validate = check_validate(validate)
      @accept = check_accept(accept)
      @max_length = check_max_length(max_length)
      @value = value.dup
      @placeholder = placeholder
      @mask = check_mask(mask)
      @cursor = clusters.length
    end

    # Replaces the value as new(value:) sets it: as given, past accept: and
    # max_length:, with the cursor at the end. Emits nothing; ChangedEvent
    # is for the user's edits.
    def value=(text)
      @value = text.dup
      @cursor = clusters.length
      request_render
    end

    def mask=(mask)
      @mask = check_mask(mask)
      request_render
    end

    # Whether the validate: callable accepts the current value (always
    # true without one). The callable gets the real value, masked or not,
    # and runs on every call and every render, so it may read other state
    # (a confirm field comparing against a password field) but should be
    # cheap. A value it rejects is drawn in theme.error_fg.
    def valid? = verdict == true

    # Why the value is invalid: the String the validate: callable returned,
    # or nil when it is valid or the callable returned false.
    def error = verdict.then { |v| v if v.is_a?(String) }

    # Shows the value unless the field is masked; never the Sigil's
    # internals, which hold the value too.
    def inspect
      shown = @mask ? "[masked]" : @value.inspect
      "#<#{self.class.name} value=#{shown} cursor=#{@cursor}#{" mask=#{@mask.inspect}" if @mask}>"
    end

    def to_s = inspect
    def pretty_print(pp) = pp.text(inspect)

    # One row, of any width. See region(height: :content).
    def content_size(**) = { width: nil, height: 1 }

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
      when :left         then edge?(event, @cursor.zero?) ? emit(event) : @cursor = [@cursor - 1, 0].max
      when :right        then edge?(event, @cursor >= clusters.length) ? emit(event) : step_right
      when :home         then @cursor = 0
      when :end          then @cursor = clusters.length
      when :enter        then emit SubmittedEvent.new(value: @value, masked: !@mask.nil?)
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
      visible  = shown_clusters[offset..] || []
      cursor_x = Thaum.display_width(visible.take(@cursor - offset).join)
      canvas.fill(bg: theme.input_bg)
      if @value.empty? && @placeholder
        canvas.text(content: @placeholder, fg: theme.muted_fg, bg: theme.input_bg)
      else
        canvas.text(content: visible.join, fg: valid? ? theme.fg : theme.error_fg, bg: theme.input_bg)
      end
      canvas.cursor(x: cursor_x, y: 0) if focused?
    end

    private

    # An unmodified arrow with nowhere further to go is passed on.
    def edge?(event, at_edge) = at_edge && !(event.ctrl? || event.alt? || event.shift?)

    def step_right = @cursor = [@cursor + 1, clusters.length].min

    def clusters = @value.grapheme_clusters

    # What the field draws, one entry per cluster of the value: the value's
    # own clusters, or the mask repeated so the real widths never show.
    def shown_clusters = @mask ? Array.new(clusters.length, @mask) : clusters

    # The mask is drawn once per cluster, so two copies side by side must
    # stay two clusters: a trailing joiner would fuse them into one.
    def check_mask(mask)
      return mask if mask.nil?
      return mask if mask.is_a?(String) && (mask * 2).grapheme_clusters.length == 2 && Thaum.display_width(mask) == 1

      raise ArgumentError, "mask must be one single-column character or nil, got #{mask.inspect}"
    end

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
      emit ChangedEvent.new(value: @value, masked: !@mask.nil?) unless @value == old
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

    def insert(text)
      text = admit(text)
      splice(text, before: @cursor, cut: @cursor) unless text.empty?
    end

    # The part of +text+ that accept: and max_length: let in: the clusters
    # accept: rejects are dropped, and the rest are cut to fit max_length:.
    def admit(text)
      parts = text.grapheme_clusters
      parts = parts.select { |c| accepts?(c) } if @accept
      parts = parts.first(room_for(parts)) if @max_length
      parts.join
    end

    # How many of +parts+, inserted at the cursor, keep the value within
    # max_length: clusters. The count is taken on the joined value, since
    # a part can fuse with its neighbor (a combining mark completing the
    # cluster before it). The plain room is always safe, as fusing only
    # lowers the count; beyond it, each further part is kept while the
    # joined value still fits.
    def room_for(parts)
      kept = parts.length.clamp(0, [@max_length - clusters.length, 0].max)
      kept += 1 while kept < parts.length && clusters_with(parts.first(kept + 1)) <= @max_length
      kept
    end

    def clusters_with(parts)
      (clusters[0...@cursor] + parts + clusters[@cursor..]).join.grapheme_clusters.length
    end

    def accepts?(cluster) = @accept.is_a?(Regexp) ? @accept.match?(cluster) : @accept.call(cluster)

    # The validate: callable's answer for the current value, normalized:
    # true when valid, false when invalid with no reason, else the reason.
    # The message names only the class it got: the value may be a password.
    def verdict
      return true unless @validate

      case (result = @validate.call(@value))
      when nil, true then true
      when false, String then result
      else raise TypeError, "validate must return nil, true, false or a String, got #{result.class}"
      end
    end

    def check_validate(validate)
      return validate if validate.nil? || validate.respond_to?(:call)

      raise ArgumentError, "validate must respond to call, got #{validate.inspect}"
    end

    def check_accept(accept)
      return accept if accept.nil? || accept.is_a?(Regexp) || accept.respond_to?(:call)

      raise ArgumentError, "accept must be a Regexp or respond to call, got #{accept.inspect}"
    end

    def check_max_length(max_length)
      return max_length if max_length.nil? || (max_length.is_a?(Integer) && max_length.positive?)

      raise ArgumentError, "max_length must be a positive Integer, got #{max_length.inspect}"
    end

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
      before = shown_clusters.take(@cursor)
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
