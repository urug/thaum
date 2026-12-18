# frozen_string_literal: true

module Thaum
  module Codex
    # Optional helpers for a Sigil or Octagram inside a Codex (a page, or the
    # chrome). Any Sigil or Octagram can be a page without this; include it
    # to navigate from inside one. Each verb emits the matching request
    # event, which the innermost enclosing Codex handles, so the page never
    # needs to know which Codex that is.
    module Navigation
      def turn_to(page:, remember: true) = emit(TurnTo.new(page:, remember:))
      def turn_next  = emit(TurnNext.new)
      def turn_prev  = emit(TurnPrev.new)
      def turn_first = emit(TurnFirst.new)
      def turn_last  = emit(TurnLast.new)
      def back       = emit(Back.new)

      def consult(page:, on_cancel: nil, &block)
        emit(Consult.new(page:, on_cancel:, callback: block))
      end

      # Ends the consult that brought the user here. With none open, the
      # Answer keeps bubbling up, so an outer Codex or the App can handle it.
      def answer(value) = emit(Answer.new(value:))
    end
  end
end
