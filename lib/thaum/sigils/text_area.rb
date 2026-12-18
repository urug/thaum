# frozen_string_literal: true

require_relative "text_area/viewport"
require_relative "text_area/visual_rows"

module Thaum
  # Multi-line editable text. Enter inserts a line break; a key from
  # +submit_keys+ (Ctrl-S or Alt-Enter by default) emits SubmittedEvent.
  # Tab and other Ctrl/Alt-modified characters bubble, so focus traversal
  # and app shortcuts keep working. The wheel scrolls the view and may
  # leave the cursor out of sight; the next key that moves or edits the
  # cursor scrolls back to it.
  #
  # +wrap:+ :none (the default) keeps each line on one row and scrolls the
  # view both ways to keep the cursor visible. :char breaks a long line
  # into rows at the view width; :word breaks after whitespace, and
  # char-breaks a word wider than the view. Wrapped views never scroll
  # sideways, and a wide character never splits across rows.
  class TextArea
    include Sigil
    include Viewport

    SubmittedEvent = Thaum::Event.define(:value)

    WHEEL_STEP = ScrollView::WHEEL_STEP

    DEFAULT_SUBMIT_KEYS = [
      KeyEvent.new(key: "s", ctrl: true),
      KeyEvent.new(key: :enter, alt: true)
    ].freeze

    # Matched against `event.to_h.slice(*SUBMIT_MATCH)` so a submit key
    # given as a KeyEvent compares on key and modifiers only.
    SUBMIT_MATCH = %i[key ctrl alt shift].freeze

    WRAP_MODES = %i[none char word].freeze

    def initialize(value: "", submit_keys: DEFAULT_SUBMIT_KEYS, tab_width: 4, wrap: :none)
      unless tab_width.is_a?(Integer) && tab_width.positive?
        raise ArgumentError, "tab_width must be a positive Integer, got #{tab_width.inspect}"
      end
      unless WRAP_MODES.include?(wrap)
        raise ArgumentError, "wrap must be one of #{WRAP_MODES.inspect}, got #{wrap.inspect}"
      end

      @tab_width = tab_width
      @wrap = wrap
      @submit_keys = submit_keys.map { |k| k.to_h.slice(*SUBMIT_MATCH) }
      @top     = 0   # logical line holding the first visible row
      @top_sub = 0   # which of that line's rows is first visible
      @left    = 0   # first visible display column (wrap: :none only)
      @page    = 1   # viewport height at the last render, for page up/down
      @width   = nil # viewport width at the last render, for wrapping
      @follow  = true # false once the wheel scrolls; render then keeps the view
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
      lines_changed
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
      when :wheel_up   then scroll_rows(-WHEEL_STEP)
      when :wheel_down then scroll_rows(WHEEL_STEP)
      else
        return emit(event) unless event.action == :press && event.button == :left

        index = (top_row + event.y).clamp(0, visual_rows.length - 1)
        @row, @col = logical_position(index, @left + event.x)
        @goal = nil
        @follow = true
      end
    end

    def render(canvas:, theme:)
      return unless canvas.width.positive? && canvas.height.positive?

      @page = canvas.height
      self.width = canvas.width
      place_view(canvas.width, canvas.height)
      canvas.fill(bg: theme.input_bg)
      draw_rows(canvas, theme)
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
      when :home      then event.ctrl? ? place(0, 0) : move_home
      when :end       then event.ctrl? ? place_at_end(@lines.length - 1) : move_end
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

    # Moves +delta+ visual rows, keeping the display column (within the row)
    # the cursor had before the first vertical move, so it survives passing
    # through short rows. Past the first row the cursor goes to the start of
    # the text; past the last, its end.
    def move_vertical(delta)
      index, x = visual_position(@row, @col)
      target = index + delta
      return place(0, 0) if target.negative?
      return place_at_end(@lines.length - 1) if target >= visual_rows.length

      @goal ||= x
      @row, @col = logical_position(target, @goal)
    end

    # Home and End act on the visual row, which is what the user sees as the
    # line; pressed again at that edge they go to the logical line's edge.
    # With wrap: :none the two are the same.
    def move_home
      row = visual_rows[visual_position(@row, @col).first]
      place(@row, @col == row.start ? 0 : row.start)
    end

    # The end of a row that is not its line's last is the next row's start,
    # so End stops before the row's last cluster to stay on this row.
    def move_end
      index = visual_position(@row, @col).first
      row   = visual_rows[index]
      edge  = visual_rows.last_row_of_line?(index) ? row.stop : row.stop - 1
      @col == edge ? place_at_end(@row) : place(@row, edge)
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
      lines_changed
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
      lines_changed
    end

    # --- Visual rows ---
    #
    # visual_rows, visual_position and logical_position are the mapping
    # between (line, cluster) and (row index, display column); see
    # VisualRows. Rebuilt lazily after any change to the text or width.

    def visual_rows = @visual_rows ||= VisualRows.new(@lines, wrap: @wrap, width: @width)

    def visual_position(line, col) = visual_rows.visual_position(line, col)

    def logical_position(index, x) = visual_rows.logical_position(index, x)

    def lines_changed = @visual_rows = nil

    def wrapping? = @wrap != :none

    def width=(width)
      return if @width == width

      @width = width
      lines_changed if wrapping?
    end
  end
end
