# frozen_string_literal: true

require_relative "text_area/history"
require_relative "text_area/motion"
require_relative "text_area/selection"
require_relative "text_area/viewport"
require_relative "text_area/visual_rows"
require_relative "text_area/wrapping"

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
  #
  # Shift with a movement key, or a mouse drag, selects (see Selection).
  # Ctrl or Alt with Left/Right moves by word, and with Shift selects by
  # word. A select-all key (Ctrl-A by default) selects the whole text, and a
  # double-click selects the word under the pointer.
  # Typing, Enter, Backspace, Delete or a paste replaces the selection.
  # With a selection, a copy key (Ctrl-Insert or Alt-C) emits CopiedEvent
  # with its text and a cut key (Shift-Delete or Ctrl-X) also deletes it;
  # without one those keys act as before. Ctrl-C can't copy: Thaum
  # reserves it to quit.
  class TextArea
    include Sigil
    include Motion
    include Selection
    include Viewport
    include Wrapping

    SubmittedEvent = Thaum::Event.define(:value)

    WHEEL_STEP = ScrollView::WHEEL_STEP
    # Seconds between auto-scroll steps while a selection drag is held past
    # the top or bottom edge. Timers fire at most once per tick (0.1s by
    # default), so the tick rate caps it.
    AUTO_SCROLL_INTERVAL = 0.05

    DEFAULT_SUBMIT_KEYS = [
      KeyEvent.new(key: "s", ctrl: true),
      KeyEvent.new(key: :enter, alt: true)
    ].freeze

    # Matched against `event.to_h.slice(*SUBMIT_MATCH)` so a submit, copy or
    # cut key given as a KeyEvent compares on key and modifiers only.
    SUBMIT_MATCH = %i[key ctrl alt shift].freeze

    WRAP_MODES = %i[none char word].freeze

    MOVEMENT_KEYS = %i[left right up down page_up page_down home end].freeze

    def initialize(value: "", submit_keys: DEFAULT_SUBMIT_KEYS, tab_width: 4, wrap: :none,
                   copy_keys: DEFAULT_COPY_KEYS, cut_keys: DEFAULT_CUT_KEYS,
                   select_all_keys: DEFAULT_SELECT_ALL_KEYS, clock: DEFAULT_CLOCK)
      unless tab_width.is_a?(Integer) && tab_width.positive?
        raise ArgumentError, "tab_width must be a positive Integer, got #{tab_width.inspect}"
      end

      @tab_width = tab_width
      @submit_keys = key_matchers(submit_keys)
      @copy_keys   = key_matchers(copy_keys)
      @cut_keys    = key_matchers(cut_keys)
      @select_all_keys = key_matchers(select_all_keys)
      @clock = clock # seconds, monotonic; times double-clicks
      @last_click = nil # [line, cluster, time] of the last plain press
      @top     = 0   # logical line holding the first visible row
      @top_sub = 0   # which of that line's rows is first visible
      @left    = 0   # first visible display column (wrap: :none only)
      @page    = 1   # viewport height at the last render, for page up/down
      @width   = nil # viewport width at the last render, for wrapping
      @follow  = true # false once the wheel scrolls; render then keeps the view
      self.wrap  = wrap
      self.value = value
    end

    def value = @lines.join("\n")

    # Replaces the text and puts the cursor at its end. The text is cleaned
    # as a paste is: line breaks normalized, tabs expanded to the tab stops
    # of their own line, other control characters dropped. So +value+ need
    # not return exactly what was assigned.
    def value=(text)
      @lines = drop_controls(text.to_s).split("\n", -1).map { |line| expand_line(line, +"") }
      @lines = [+""] if @lines.empty?
      @row = @lines.length - 1
      @col = clusters(@row).length
      @goal = nil
      @anchor = nil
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
      return if copy_or_cut(event)
      return select_all if select_all_key?(event)
      return insert_or_bubble(event) if event.key.is_a?(String)

      handle_named_key(event) || emit(event)
    end

    # Line breaks (CRLF, CR, LF) become line breaks, tabs spaces up to the
    # next multiple of +tab_width+ columns, and every other control character
    # is dropped. The paste is consumed. It replaces the selection, except
    # that one which cleans to nothing changes nothing.
    def on_paste(event)
      text = drop_controls(event.text)
      insert(expand_tabs(text)) unless text.empty?
    end

    def on_mouse(event)
      case event.button
      when :wheel_up   then scroll_rows(-WHEEL_STEP)
      when :wheel_down then scroll_rows(WHEEL_STEP)
      else
        stop_auto_scroll unless event.action == :scroll # a sideways swipe leaves a drag alone
        return emit(event) unless event.button == :left && %i[press drag].include?(event.action)

        select_at(event)
        start_auto_scroll(event) if event.action == :drag && past_edge?(event)
      end
    end

    # A press held through an unmount must not keep scrolling on a remount.
    # (Unmount already cancelled the timer itself.)
    def reset_pointer_state
      super # Selection forgets the last click
      forget_auto_scroll
    end

    def render(canvas:, theme:)
      return unless canvas.width.positive? && canvas.height.positive?

      @page = canvas.height
      self.width = canvas.width
      place_view(canvas.width, canvas.height)
      canvas.fill(bg: theme.input_bg)
      draw_rows(canvas, theme)
      draw_selection(canvas, theme)
      draw_cursor(canvas) if focused?
    end

    private

    def normalize_breaks(text) = text.gsub(/\r\n?/, "\n")

    # Normalizes line breaks and drops every control character but tab and LF.
    def drop_controls(text) = normalize_breaks(text).gsub(/[^\t\n[:^cntrl:]]/, "")

    # Moves the cursor to the row and column under the pointer. A drag to a
    # row past the top or bottom edge (only a captured drag can be there)
    # scrolls that row to the edge now, so the next auto-scroll step starts
    # from the new view without waiting for a render. A press is always
    # inside, and leaves the view to render.
    def select_at(event)
      index = (top_row + event.y).clamp(0, visual_rows.length - 1)
      mouse_select(*logical_position(index, @left + event.x), extend: event.action == :drag || event.shift?)
      @follow = true
      return unless event.action == :drag

      if index < top_row
        self.top_row = index
      elsif index >= top_row + @page
        self.top_row = (index - @page + 1).clamp(0, last_top)
      end
    end

    def past_edge?(event) = event.y.negative? || event.y >= @page

    # Replays the last drag on each step: its row is as far past the edge
    # as the pointer, so the farther out the pointer, the faster the scroll.
    # Always extend: true, so a step never counts as a click.
    def start_auto_scroll(event)
      @edge_drag = event
      return if @auto_scroll

      @auto_scroll = every(AUTO_SCROLL_INTERVAL) { auto_scroll_step }
    end

    # Renders only when the step moved the cursor: held at the first or
    # last line, it keeps running quietly until the release.
    def auto_scroll_step
      return stop_auto_scroll unless @edge_drag && mouse_captured?

      before = cursor
      select_at(@edge_drag)
      request_render unless cursor == before
    end

    def stop_auto_scroll
      @auto_scroll&.cancel
      forget_auto_scroll
    end

    def forget_auto_scroll
      @auto_scroll = nil
      @edge_drag   = nil
    end

    # Tab stops are display columns from the start of the line, so the first
    # pasted line counts what is already left of the cursor (or of the
    # selection it replaces). Each stop is
    # measured on the whole line so far, because pasted text can complete a
    # cluster the cursor's prefix started (👨 + ZWJ👩 is one wide character).
    def expand_tabs(text)
      first, *rest = text.split("\n", -1)
      row, col = selection&.begin || cursor
      prefix = clusters(row).take(col).join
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

    def key_matchers(keys) = keys.map { |k| k.to_h.slice(*SUBMIT_MATCH) }

    def submit_key?(event) = @submit_keys.include?(event.to_h.slice(*SUBMIT_MATCH))

    # Ctrl/Alt+char (or Enter) is a shortcut, not text.
    def plain?(event) = !(event.ctrl? || event.alt?)

    # Alt-B/Alt-F are the only character shortcuts TextArea keeps (besides
    # the configurable copy, cut and select-all keys); the rest bubble.
    def insert_or_bubble(event) = plain?(event) ? insert(event.key) : move_by_word(event) || emit(event)

    # Returns nil for keys TextArea does not handle, so they bubble. A
    # handled key brings the view back to the cursor after the wheel.
    def handle_named_key(event)
      return move(event) if MOVEMENT_KEYS.include?(event.key)

      case event.key
      when :enter     then plain?(event) ? insert("\n") : return
      when :backspace then replace_selection || backspace
      when :delete    then replace_selection || delete_forward
      else return
      end
      @follow = true
    end

    # Rebuilds the current line from the clusters before +before+, +text+
    # (which may contain line breaks), and the clusters from +cut+ on. The
    # cursor ends just after +text+; if text fuses with its neighbour into
    # one cluster, the cursor moves to the end of that cluster.
    def splice(text, before:, cut:)
      parts = clusters(@row)
      replace_span(@row..@row, parts[0...before].join, text, parts[cut..].join)
    end

    # Replaces lines +rows+ with +head+ + +text+ + +tail+, built as strings
    # in one step so the cursor lands just after +text+ even when head and
    # tail would fuse into one cluster without it.
    def replace_span(rows, head, text, tail)
      first, *rest = (head + text).split("\n", -1)
      new_lines = [first || +"", *rest]
      last = new_lines.pop
      @lines[rows] = [*new_lines, last + tail]
      @row  = rows.begin + new_lines.length
      @col  = cluster_index_at(@row, last.length)
      @goal = nil
      @anchor = nil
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
      replace_selection(text) || splice(text, before: @col, cut: @col)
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
      @anchor = nil
      lines_changed
    end
  end
end
