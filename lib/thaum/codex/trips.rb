# frozen_string_literal: true

module Thaum
  module Codex
    # Consult/answer: a stack of one-page trips. Each trip remembers the page
    # that consulted, the consulted page, the history as it was, the answer
    # block and an optional on_cancel. A trip lasts only while its page is
    # current: any turn away other than a nested consult or an answer
    # cancels it.
    module Trips
      Trip = Struct.new(:from, :page, :history, :callback, :on_cancel, keyword_init: true) do
        # Consulted the page it was on: no turn there, none back.
        def in_place? = from == page
      end
      private_constant :Trip

      # Go to `page`, and come back here with the value it answers. Returns
      # the page's name, or nil when consulting the current page in place.
      def consult(page:, on_cancel: nil, &block)
        ensure_page!(page)
        from = current_page_name
        navigation do
          codex_trips << Trip.new(from:, page:, history: codex_history.dup, callback: block, on_cancel:)
          next if page == from

          change_page(from, page, push: true)
          page
        end
      end

      # End the innermost consult: restore history, return to the consulting
      # page, then call the consult's block with `value`. Returns the page
      # turned to; nil with no consult open, or after an in-place trip.
      def answer(value)
        return unless consulting?

        navigation do
          trip = codex_trips.pop
          @codex_history = trip.history
          change_page(current_page_name, trip.from, push: false) unless trip.in_place?
          Thaum.safe_invoke("#{self.class} consult block") { trip.callback&.call(value) }
          trip.in_place? ? nil : trip.from
        end
      end

      def consulting? = !codex_trips.empty?

      private

      def codex_trips = (@codex_trips ||= [])

      # Pop every trip whose page a turn to `dest` leaves, innermost first.
      def trips_left_for(dest)
        left = []
        left << codex_trips.pop while consulting? && codex_trips.last.page != dest
        left
      end

      # `back` on a page consulted in place: cancel that trip, stay put.
      def cancel_in_place_trip
        return false unless consulting? && codex_trips.last.in_place?

        cancel_trips([codex_trips.pop])
        true
      end

      def cancel_trips(trips)
        trips.each do |trip|
          Thaum.safe_invoke("#{self.class} consult on_cancel") { trip.on_cancel&.call }
        end
      end
    end
    private_constant :Trips
  end
end
