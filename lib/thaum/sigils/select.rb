# frozen_string_literal: true

module Thaum
  class Select
    include Sigil

    SelectedEvent = Thaum::Event.define(:index, :item)

    attr_reader :items

    # An out-of-range cursor is clamped to the items, as in Tabs.
    def initialize(items:, cursor: 0)
      @items  = items
      @cursor = cursor
      @cursor = self.cursor
    end

    # Replace the items, keeping the cursor on the same index or on the last
    # item if the list got shorter.
    def items=(new_items)
      @cursor = cursor # settle against the old items first
      @items  = new_items
      @cursor = cursor
      request_render
    end

    # Always within the items (0 when empty), even after the caller changed
    # the items array in place.
    def cursor = @cursor.clamp(0, [items.length - 1, 0].max)

    def current = items[cursor]

    def on_key(event)
      case event.key
      when :down  then @cursor = [cursor + 1, items.length - 1].min if items.any?
      when :up    then @cursor = [cursor - 1, 0].max
      when :enter then emit_selected
      else emit(event)
      end
    end

    def render(canvas:, theme:)
      @cursor = cursor # settle an in-place shrink where it is drawn
      offset  = scroll_offset(canvas.height)
      visible_range = offset...(offset + canvas.height)

      visible_range.each_with_index do |item_idx, row_idx|
        item = items[item_idx] or next
        row  = canvas.row(row_idx) or break

        selected = item_idx == cursor
        bg = selected ? theme.selection : theme.bg
        fg = selected ? theme.selection_fg : theme.fg
        row.fill(fg: fg, bg: bg, highlight: selected)
        row.text(content: item.to_s, fg: fg, bg: bg)
      end
    end

    private

    def emit_selected
      return if items.empty?

      emit SelectedEvent.new(index: cursor, item: items[cursor])
    end

    def scroll_offset(height)
      return 0 if cursor < height

      cursor - height + 1
    end
  end
end
