# frozen_string_literal: true

module Thaum
  # Multi-line editable text. Enter inserts a line break; a key from
  # +submit_keys+ (Ctrl-S or Alt-Enter by default) emits SubmittedEvent.
  # Tab and other Ctrl/Alt-modified characters bubble, so focus traversal
  # and app shortcuts keep working. Lines do not wrap: the view scrolls
  # both ways to keep the cursor visible. The wheel scrolls the view and
  # may leave the cursor out of sight; the next key that moves or edits
  # the cursor scrolls back to it.
  class TextArea
    include Sigil

    SubmittedEvent = Thaum::Event.define(:value)

    WHEEL_STEP = ScrollView::WHEEL_STEP

    DEFAULT_SUBMIT_KEYS = [
      KeyEvent.new(key: "s", ctrl: true),
      KeyEvent.new(key: :enter, alt: true)
    ].freeze

    # Matched against `event.to_h.slice(*SUBMIT_MATCH)` so a submit key
    # given as a KeyEvent compares on key and modifiers only.
    SUBMIT_MATCH = %i[key ctrl alt shift].freeze

    def initialize(value: "", submit_keys: DEFAULT_SUBMIT_KEYS, tab_width: 4)
      unless tab_width.is_a?(Integer) && tab_width.positive?
        raise ArgumentError, "tab_width must be a positive Integer, got #{tab_width.inspect}"
      end

      @tab_width = tab_width
      @submit_keys = submit_keys.map { |k| k.to_h.slice(*SUBMIT_MATCH) }
      @top  = 0 # first visible line
      @left = 0 # first visible display column
      @page = 1 # viewport height at the last render, for page up/down
      @follow = true # false once the wheel scrolls; render then keeps @top
      self.value = value
    end

    def value = @lines.join("\n")

    # Replaces the text and puts the cursor at its end.
    def value=(text)
      @lines = normalize_breaks(text.to_s).split("\n", -1)
      @lines = [+""] if @lines.empty?
      @row = @lines.length - 1
      @col = clusters(@row).length
      @goal = nil
      @follow = true
      request_render
    end

    def clear = self.value = ""

    # [line, cluster index within the line]. Clusters are what the user
    # sees as characters: "👍🏽" is one step for the arrows.
    def cursor = [@row, @col]

    def on_key(event)
      return emit(SubmittedEvent.new(value: value)) if submit_key?(event)
      return insert_or_bubble(event) if event.key.is_a?(String)

      handle_named_key(event) || emit(event)
    end

    # Line breaks (CRLF, CR, LF) become line breaks, tabs spaces up to the
    # next multiple of +tab_width+ columns, and every other control character
    # is dropped. The paste is consumed.
    def on_paste(event)
      text = normalize_breaks(event.text).gsub(/[^\t\n[:^cntrl:]]/, "")
      insert(expand_tabs(text)) unless text.empty?
    end

    def on_mouse(event)
      case event.button
      when :wheel_up   then scroll_lines(-WHEEL_STEP)
      when :wheel_down then scroll_lines(WHEEL_STEP)
      else
        return emit(event) unless event.action == :press && event.button == :left

        @row  = (@top + event.y).clamp(0, @lines.length - 1)
        @col  = index_at_column(@row, @left + event.x)
        @goal = nil
        @follow = true
      end
    end

    def render(canvas:, theme:)
      return unless canvas.width.positive? && canvas.height.positive?

      @page = canvas.height
      place_view(canvas.width, canvas.height)
      canvas.fill(bg: theme.input_bg)
      canvas.height.times do |y|
        line = @lines[@top + y] or break
        x, visible = visible_slice(line, canvas.width)
        canvas.text(content: visible, x: x, y: y, fg: theme.fg, bg: theme.input_bg)
      end
      draw_cursor(canvas) if focused?
    end

    private

    def normalize_breaks(text) = text.gsub(/\r\n?/, "\n")

    # Tab stops are display columns from the start of the line, so the first
    # pasted line counts what is already left of the cursor. Each stop is
    # measured on the whole line so far, because pasted text can complete a
    # cluster the cursor's prefix started (👨 + ZWJ👩 is one wide character).
    def expand_tabs(text)
      first, *rest = text.split("\n", -1)
      prefix = clusters(@row).take(@col).join
      [expand_line(first, prefix), *rest.map { |line| expand_line(line, +"") }].join("\n")
    end

    def expand_line(line, head)
      line.gsub(/([^\t]*)\t/) do
        head += ::Regexp.last_match(1)
        pad = " " * (@tab_width - (Thaum.display_width(head) % @tab_width))
        head += pad
        ::Regexp.last_match(1) + pad
      end
    end

    def clusters(row) = @lines[row].grapheme_clusters

    def submit_key?(event) = @submit_keys.include?(event.to_h.slice(*SUBMIT_MATCH))

    # Ctrl/Alt+char (or Enter) is a shortcut, not text.
    def plain?(event) = !(event.ctrl? || event.alt?)

    def insert_or_bubble(event) = plain?(event) ? insert(event.key) : emit(event)

    # Inside the view only: the wheel can scroll the cursor out of it.
    def draw_cursor(canvas)
      x = cursor_column - @left
      y = @row - @top
      canvas.cursor(x: x, y: y) if x.between?(0, canvas.width - 1) && y.between?(0, canvas.height - 1)
    end

    # Returns nil for keys TextArea does not handle, so they bubble. A
    # handled key brings the view back to the cursor after the wheel.
    def handle_named_key(event)
      case event.key
      when :enter     then plain?(event) ? insert("\n") : return
      when :backspace then backspace
      when :delete    then delete_forward
      when :left      then move_left
      when :right     then move_right
      when :up        then move_vertical(-1)
      when :down      then move_vertical(1)
      when :page_up   then move_vertical(-@page)
      when :page_down then move_vertical(@page)
      when :home      then event.ctrl? ? place(0, 0) : place(@row, 0)
      when :end       then event.ctrl? ? place_at_end(@lines.length - 1) : place_at_end(@row)
      else return
      end
      @follow = true
    end

    def place(row, col)
      @row  = row
      @col  = col
      @goal = nil
    end

    def place_at_end(row) = place(row, clusters(row).length)

    def move_left
      if @col.positive? then place(@row, @col - 1)
      elsif @row.positive? then place_at_end(@row - 1)
      end
    end

    def move_right
      if @col < clusters(@row).length then place(@row, @col + 1)
      elsif @row < @lines.length - 1 then place(@row + 1, 0)
      end
    end

    # Moves +delta+ lines, keeping the display column the cursor had before
    # the first vertical move (so it survives passing through short lines).
    # Past the first line the cursor goes to its start; past the last, its end.
    def move_vertical(delta)
      target = @row + delta
      return place(0, 0) if target.negative?
      return place_at_end(@lines.length - 1) if target >= @lines.length

      @goal ||= cursor_column
      @row = target
      @col = index_at_column(@row, @goal)
    end

    # Display column of the cursor within its line.
    def cursor_column = Thaum.display_width(clusters(@row).take(@col).join)

    # Cluster index on +row+ whose start is the last at or before +column+:
    # a column inside a wide character lands before it.
    def index_at_column(row, column)
      width = 0
      clusters(row).each_with_index do |c, i|
        width += Thaum.display_width(c)
        return i if width > column
      end
      clusters(row).length
    end

    # Rebuilds the current line from the clusters before +before+, +text+
    # (which may contain line breaks), and the clusters from +cut+ on. The
    # cursor ends just after +text+; if text fuses with its neighbour into
    # one cluster, the cursor moves to the end of that cluster.
    def splice(text, before:, cut:)
      parts = clusters(@row)
      head, *rest = (parts[0...before].join + text).split("\n", -1)
      head ||= +""
      tail = parts[cut..].join
      new_lines = [head, *rest]
      last = new_lines.pop
      @lines[@row, 1] = [*new_lines, last + tail]
      @row += new_lines.length
      @col  = cluster_index_at(@row, last.length)
      @goal = nil
    end

    # Number of clusters on +row+ that start before codepoint offset +pos+.
    def cluster_index_at(row, pos)
      start = 0
      clusters(row).count do |c|
        starts_before = start < pos
        start += c.length
        starts_before
      end
    end

    def insert(text)
      @follow = true
      splice(text, before: @col, cut: @col)
    end

    def backspace
      if @col.positive?
        splice("", before: @col - 1, cut: @col)
      elsif @row.positive?
        @row -= 1
        join_next_line
      end
    end

    def delete_forward
      if @col < clusters(@row).length
        splice("", before: @col, cut: @col + 1)
      elsif @row < @lines.length - 1
        join_next_line
      end
    end

    # Appends the next line to the cursor's line, cursor at the seam.
    def join_next_line
      seam = @lines[@row].length
      @lines[@row] = @lines[@row] + @lines.delete_at(@row + 1)
      @col  = cluster_index_at(@row, seam)
      @goal = nil
    end

    # Vertical scrolling is counted in lines and lives here: +scroll_lines+
    # for the wheel, +last_top+ for its limit, +place_view+ and
    # +scroll_into_view+ for render. Soft wrap changes what a line is in all
    # of them.

    # Follows the cursor unless the wheel has taken over; then only keeps
    # @top in range, since the height may have changed since the wheel.
    def place_view(width, height)
      return scroll_into_view(width, height) if @follow

      @top = @top.clamp(0, last_top)
    end

    # Scrolls +delta+ lines and stops following the cursor, so render keeps
    # the view where the wheel put it. Stops at the first line and the last
    # page, using the height from the last render.
    def scroll_lines(delta)
      @follow = false
      @top = (@top + delta).clamp(0, last_top)
    end

    # The top line that puts the last line at the bottom of the view.
    def last_top = [@lines.length - @page, 0].max

    # Moves the window the least distance that puts the cursor inside it.
    # The cursor may sit one column past the last character, so it needs
    # a column of its own at the right edge.
    def scroll_into_view(width, height)
      @top  = @row if @row < @top
      @top  = @row - height + 1 if @row >= @top + height
      col   = cursor_column
      @left = col if col < @left
      @left = col - width + 1 if col >= @left + width
      @top  = @top.clamp(0, [@lines.length - 1, 0].max)
      @left = [@left, 0].max
    end

    # The part of +line+ inside columns @left...@left + width, and the x to
    # draw it at. A wide character straddling the left edge is dropped and
    # the rest keeps its true column, so it lines up with the cursor.
    def visible_slice(line, width)
      col = 0
      x   = nil
      out = +""
      line.each_grapheme_cluster do |c|
        w = Thaum.display_width(c)
        if col >= @left
          break if col + w > @left + width

          x ||= col - @left
          out << c
        end
        col += w
      end
      [x || 0, out]
    end
  end
end
