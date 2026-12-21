# frozen_string_literal: true

module Thaum
  class Select
    # The query a Select built with filter: true narrows its items by, and
    # the rows that query leaves: FuzzyMatcher::Results, best match first.
    # An empty query leaves every item, in order.
    class Filter
      attr_reader :query

      def initialize
        @query = ""
      end

      def active? = !@query.empty?

      # Edits the query for a typing key and returns true, or returns false
      # for a key it leaves alone. A plain character is typed (Ctrl and Alt
      # chords are shortcuts, as in TextInput); Backspace deletes the last
      # character and Escape clears the query, but only when there is one.
      def on_key(event)
        key = event.key
        case key
        when String then return false if event.ctrl? || event.alt?
        when :backspace, :escape then return false unless active?
        else return false
        end
        @query = edited(key)
        true
      end

      # Appends pasted text, flattened to one line like TextInput's paste.
      # Returns whether the query changed.
      def paste(text)
        text = text.gsub(/[\r\n]+/, " ").tr("\t", " ").gsub(/[[:cntrl:]]/, "")
        return false if text.empty?

        @query += text
        true
      end

      # The rows for items, recomputed when the query or an item's text
      # changes. The check reads every item's to_s, since that is what is
      # matched and an item's own hash may be its identity, which a new label
      # leaves alone. Inside holding the check is made once and then trusted.
      def rows(items)
        return @rows if @held.equal?(items) && @rows_key&.first == @query

        key = [@query, items.map(&:to_s).hash]
        @rows = FuzzyMatcher.new(@query).filter(items) unless @rows_key == key
        @rows_key = key
        @held = items if @holding
        @rows
      end

      # Runs the block with the items taken as unchanged after rows first
      # checks them: for a render, which reads the rows once per row drawn
      # and can't change the items while it draws.
      def holding
        outer = @holding
        @holding = true
        yield
      ensure
        @holding = outer
        @held = nil unless outer
      end

      # index when it is one of items' rows, else the best match's index
      # (index itself when nothing matches).
      def settle(index, items)
        return index unless active?

        rows = rows(items)
        return index if rows.empty? || rows.any? { |r| r.index == index }

        rows.first.index
      end

      private

      def edited(key)
        case key
        when :backspace then @query.each_grapheme_cluster.to_a[0...-1].join
        when :escape    then ""
        else                 @query + key
        end
      end
    end
  end
end
