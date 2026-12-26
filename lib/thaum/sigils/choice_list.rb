# frozen_string_literal: true

module Thaum
  # The list mechanics RadioGroup and MultiSelect share: items with a cursor
  # that never leaves them, Up/Down/Home/End/PageUp/PageDown, scrolling to
  # keep the cursor in view, a mark in front of each item, and a left press
  # that acts on the item under the pointer.
  #
  # Include it after Sigil: its render and on_mouse replace Sigil's defaults,
  # and included the other way round they would silently do nothing.
  #
  # The including class sets @items and @cursor, then calls settle, and
  # defines five private hooks:
  #   mark(index)         the glyph in front of the item, e.g. "[X]"
  #   marked?(index)      whether that mark is drawn in the accent color
  #   activate(index)     what Space, Enter or a click does to the item
  #   settle_marks        drop marks past the end of an in-place shrink
  #   carry_marks(new)    move the marks to the new items, before items= swaps
  #
  # It holds no constants: classes users write never include it, but the
  # rule for Thaum's mixins costs nothing to follow here.
  module ChoiceList
    attr_reader :items

    # Replace the items and ask for a frame. The cursor keeps its index, or
    # moves to the last item if the list got shorter (0 when it's empty).
    def items=(new_items)
      settle # against the old items first
      carry_marks(new_items)
      @items  = new_items
      @cursor = cursor
      request_redraw
    end

    # Always within the items (0 when empty), even after the caller changed
    # the items array in place.
    def cursor = @cursor.clamp(0, [items.length - 1, 0].max)

    # A left press on an item moves the cursor there and activates it. Rows
    # are counted from the scroll position last drawn.
    def on_mouse(event)
      return emit(event) unless event.action == :press && event.button == :left

      settle
      index = scroll_top + event.y
      return unless event.y >= 0 && index < items.length

      @cursor = index
      activate(index)
    end

    def render(canvas:, theme:)
      canvas.fill(fg: theme.fg, bg: theme.bg, highlight: false)
      @scroll_top = scroll_offset(canvas.height)

      canvas.height.times do |y|
        index = scroll_top + y
        break if index >= items.length

        row = canvas.row(y) or break
        draw_row(row: row, index: index, theme: theme)
      end
    end

    private

    # Handles a plain Space or Enter (activate) or a movement key, and
    # passes anything else on, Ctrl- and Alt-Space included. An unmodified
    # Up or Down that can't move further is passed on too, so arrow
    # navigation can carry on past the list; Page Up/Down, Home and End
    # clamp.
    def handle_list_key(event)
      return emit(event) if event.ctrl? || event.alt? # Ctrl/Alt-Space are not activation

      case event.key
      when :up         then edge?(event, cursor.zero?) ? emit(event) : move_to(cursor - 1)
      when :down       then edge?(event, cursor >= items.length - 1) ? emit(event) : move_to(cursor + 1)
      when :page_up    then move_to(cursor - page_step)
      when :page_down  then move_to(cursor + page_step)
      when :home       then move_to(0)
      when :end        then move_to(items.length - 1)
      when " ", :enter then activate(cursor) if items.any?
      else emit(event)
      end
    end

    def page_step = 10

    # An arrow with nowhere further to go, unshifted (Ctrl and Alt have
    # been passed on already).
    def edge?(event, at_edge) = at_edge && FocusMove.arrow?(event)

    def scroll_top = @scroll_top || 0

    def move_to(index)
      @cursor = index
      @cursor = cursor
    end

    # Fix the cursor and marks against the items as they are now, so an
    # in-place shrink that was acted on can't come back when they regrow.
    # Called on a key, a click and items=, never from render: a frame is
    # not input, so it mustn't decide what survives a regrowth.
    def settle
      @cursor = cursor
      settle_marks
    end

    # The first item to draw: where it was last time, moved only as far as
    # it takes to show the cursor, so a click never scrolls the row it hit
    # out from under the pointer. Never past the point where the last item
    # sits on the bottom row, so a shrunk list fills the rect again.
    def scroll_offset(height)
      return 0 if height <= 0

      top = scroll_top
      top = cursor if cursor < top
      top = cursor - height + 1 if cursor >= top + height
      top.clamp(0, [items.length - height, 0].max)
    end

    def draw_row(row:, index:, theme:)
      label = Rendering::Glyphs.utf8(items[index].to_s)
      mark  = mark(index)

      if index == cursor
        row.fill(fg: theme.selection_fg, bg: theme.selection, highlight: true)
        row.text(content: "#{mark} #{label}", fg: theme.selection_fg, bg: theme.selection)
      else
        row.text(content: mark, fg: marked?(index) ? theme.accent : theme.dim, bg: theme.bg)
        row.text(content: label, x: Thaum.display_width(mark) + 1, fg: theme.fg, bg: theme.bg)
      end
    end
  end
  private_constant :ChoiceList
end
