# frozen_string_literal: true

require_relative "choice_list"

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
  # place, a choice past the new end reads as nil until a key, a click or
  # items= drops it.
  class RadioGroup
    include Sigil
    include ChoiceList

    ChangedEvent = Thaum::Event.define(:index, :item)

    def initialize(items:, chosen: nil, cursor: chosen || 0)
      @items  = items
      @chosen = valid_choice(chosen)
      @cursor = cursor
      settle
    end

    # The chosen index, or nil for none. A choice past the end of an
    # in-place shrink reads as nil, and is dropped for good once the group
    # handles a key or a click or items= is called; until then, regrown
    # items bring it back.
    def chosen = @chosen && @chosen < items.length ? @chosen : nil

    def value = chosen && items[chosen]

    # Set the choice from code (nil for none). Emits nothing, as
    # Checkbox#indeterminate= doesn't.
    def chosen=(index)
      @chosen = valid_choice(index)
      request_redraw
    end

    # A row per item, as wide as the widest mark and label. See
    # region(height: :content).
    def content_size(**)
      widths = items.map { |item| Thaum.display_width("#{mark(0)} #{Rendering::Glyphs.utf8(item.to_s)}") }
      { width: widths.max || 0, height: items.length }
    end

    def on_key(event)
      settle
      handle_list_key(event)
    end

    private

    def mark(index)    = marked?(index) ? "(•)" : "( )"
    def marked?(index) = index == @chosen
    def settle_marks   = @chosen = chosen

    # The choice follows its item to its index in new_items, or is cleared
    # if they have no equal (==) one.
    def carry_marks(new_items)
      @chosen = chosen && new_items.index(items[chosen])
    end

    def activate(index)
      return if index == @chosen

      @chosen = index
      emit ChangedEvent.new(index: index, item: items[index])
    end

    def valid_choice(index)
      return nil if index.nil?
      return index if index.is_a?(Integer) && index.between?(0, items.length - 1)

      raise ArgumentError, "chosen #{index.inspect} is not an index into #{items.length} items"
    end
  end
end
