# frozen_string_literal: true

require_relative "choice_list"

module Thaum
  # Many of N: a list of items, each with its own check, as Checkbox draws
  # one. The cursor and the checks are separate: moving never checks.
  #
  #   toppings = MultiSelect.new(items: %w[cheese ham olives], checked: [0])
  #   toppings.value # => ["cheese"]
  #
  # Up/Down/Home/End/PageUp/PageDown move the cursor. Space or Enter toggles
  # the cursor's item, and a left click toggles the item under the pointer.
  # Ctrl-A checks every item, or clears them all when every item is already
  # checked. Each of those emits MultiSelect::ChangedEvent with the checked
  # :indices and :items, in list order; `checked=` emits nothing. The list
  # scrolls to keep the cursor in view.
  #
  # The cursor stays within the items, as Select's does. `items=` keeps the
  # cursor's index and moves each check to an equal (==) item in the new
  # list: as many of a duplicated item are checked as were before. After a
  # change to the items array in place, checks keep their indices, and those
  # past the new end are left out until a key, a click or items= drops them.
  class MultiSelect
    include Sigil
    include ChoiceList

    ChangedEvent = Thaum::Event.define(:indices, :items)

    def initialize(items:, checked: [], cursor: 0)
      @items   = items
      @checked = valid_checks(checked)
      @cursor  = cursor
      settle
    end

    # The checked indices, in list order. Checks past the end of an
    # in-place shrink are left out, and are dropped for good once the list
    # handles a key or a click or items= is called; until then, regrown
    # items bring them back.
    def checked = @checked.select { _1 < items.length }.sort

    # Set the checks from code. Emits nothing, as Checkbox#indeterminate=
    # doesn't.
    def checked=(indices)
      @checked = valid_checks(indices)
      request_redraw
    end

    def checked?(index) = checked.include?(index)

    # The checked items, in list order.
    def value = checked.map { items[_1] }

    def on_key(event)
      settle
      return select_all_or_none if select_all_key?(event)

      handle_list_key(event)
    end

    private

    def mark(index)    = marked?(index) ? "[X]" : "[ ]"
    def marked?(index) = @checked.include?(index)
    def settle_marks   = @checked.keep_if { _1 < items.length }

    # Each checked item checks the first unchecked equal (==) item in
    # new_items. Matched with ==, not a Hash, so 1 carries to 1.0.
    def carry_marks(new_items)
      wanted   = value
      @checked = Set.new
      new_items.each_with_index do |item, i|
        at = wanted.index(item)
        next unless at

        wanted.delete_at(at)
        @checked << i
      end
    end

    def activate(index)
      @checked.include?(index) ? @checked.delete(index) : @checked.add(index)
      emit_changed
    end

    def select_all_key?(event) = event.key == "a" && event.ctrl? && !event.alt? && !event.shift?

    def select_all_or_none
      return if items.empty?

      every    = (0...items.length).to_a
      @checked = checked == every ? Set.new : Set.new(every)
      emit_changed
    end

    def emit_changed = emit(ChangedEvent.new(indices: checked, items: value))

    def valid_checks(indices)
      bad = indices.reject { |i| i.is_a?(Integer) && i.between?(0, items.length - 1) }
      raise ArgumentError, "checked #{bad.inspect} are not indices into #{items.length} items" if bad.any?

      Set.new(indices)
    end
  end
end
