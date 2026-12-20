# frozen_string_literal: true

module Thaum
  # One of N: a list of items drawn as radio buttons, at most one chosen.
  #
  #   size = RadioGroup.new(items: %w[small medium large], chosen: 1)
  #   size.value # => "medium"
  #
  # Nothing is chosen until the user (or `chosen=`) picks an item, so a form
  # can tell "not answered" (`chosen` and `value` are nil) from a default.
  # Once an item is chosen the user can move the choice but not clear it;
  # `chosen = nil` clears it from code.
  #
  # Up/Down/Home/End/PageUp/PageDown move the cursor without choosing. Space
  # or Enter chooses the cursor's item, and a left click chooses the item
  # under the pointer. Either emits RadioGroup::ChangedEvent with the new
  # :index and :item, but only when the choice changes; `chosen=` emits
  # nothing. The list scrolls to keep the cursor in view.
  #
  # The cursor stays within the items, as Select's does. `items=` keeps the
  # cursor's index and moves the choice to the equal item in the new list
  # (clearing it if there is none). After a change to the items array in
  # place, a choice past the new end reads as nil.
  class RadioGroup
    include Sigil

    ChangedEvent = Thaum::Event.define(:index, :item)

    PAGE_STEP = 10

    attr_reader :items

    def initialize(items:, chosen: nil, cursor: chosen || 0)
      @items  = items
      @chosen = valid_choice(chosen)
      @cursor = cursor
      @cursor = self.cursor
      @offset = 0
    end

    # Replace the items. The cursor keeps its index, or moves to the last
    # item if the list got shorter. The choice follows its item to its new
    # index, or is cleared if the new items have no equal (==) one.
    def items=(new_items)
      settle # against the old items first
      item    = value
      @items  = new_items
      @chosen = item.nil? ? nil : new_items.index(item)
      @cursor = cursor
      request_render
    end

    # Always within the items (0 when empty), even after the caller changed
    # the items array in place.
    def cursor = @cursor.clamp(0, [items.length - 1, 0].max)

    # The chosen index, or nil for none. A choice past the end of an
    # in-place shrink reads as nil, and is dropped for good once the group
    # handles a key or is drawn.
    def chosen = @chosen && @chosen < items.length ? @chosen : nil

    def value = chosen && items[chosen]

    # Set the choice from code (nil for none). Emits nothing, as
    # Checkbox#indeterminate= doesn't.
    def chosen=(index)
      @chosen = valid_choice(index)
      request_render
    end

    def on_key(event)
      settle
      return emit(event) if event.ctrl? || event.alt? # Ctrl/Alt-Space are not activation

      case event.key
      when :up        then move_to(cursor - 1)
      when :down      then move_to(cursor + 1)
      when :page_up   then move_to(cursor - PAGE_STEP)
      when :page_down then move_to(cursor + PAGE_STEP)
      when :home      then move_to(0)
      when :end       then move_to(items.length - 1)
      when " ", :enter then choose(cursor)
      else emit(event)
      end
    end

    # A left press on an item moves the cursor there and chooses it. Rows
    # are counted from the scroll position last drawn.
    def on_mouse(event)
      return emit(event) unless event.action == :press && event.button == :left

      settle
      index = @offset + event.y
      return unless event.y >= 0 && index < items.length

      @cursor = index
      choose(index)
    end

    def render(canvas:, theme:)
      settle # where an in-place shrink is drawn
      canvas.fill(fg: theme.fg, bg: theme.bg, highlight: false)
      @offset = scroll_offset(canvas.height)

      canvas.height.times do |y|
        index = @offset + y
        break if index >= items.length

        row = canvas.row(y) or break
        draw_row(row: row, index: index, theme: theme)
      end
    end

    private

    def draw_row(row:, index:, theme:)
      label = Rendering::Glyphs.utf8(items[index].to_s)
      mark  = index == @chosen ? "(•)" : "( )"

      if index == cursor
        row.fill(fg: theme.selection_fg, bg: theme.selection, highlight: true)
        row.text(content: "#{mark} #{label}", fg: theme.selection_fg, bg: theme.selection)
      else
        row.text(content: mark, fg: index == @chosen ? theme.accent : theme.dim, bg: theme.bg)
        row.text(content: label, x: 4, fg: theme.fg, bg: theme.bg)
      end
    end

    def scroll_offset(height)
      return 0 if cursor < height

      cursor - height + 1
    end

    # Fix the cursor and choice against the items as they are now, so an
    # in-place shrink that was acted on can't come back when they regrow.
    def settle
      @cursor = cursor
      @chosen = chosen
    end

    def choose(index)
      return if items.empty? || index == @chosen

      @chosen = index
      emit ChangedEvent.new(index: index, item: items[index])
    end

    def move_to(index)
      @cursor = index
      @cursor = cursor
    end

    def valid_choice(index)
      return nil if index.nil?
      return index if index.is_a?(Integer) && index.between?(0, items.length - 1)

      raise ArgumentError, "chosen #{index.inspect} is not an index into #{items.length} items"
    end
  end
end
