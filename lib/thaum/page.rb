# frozen_string_literal: true

module Thaum
  # Optional helpers for a Sigil or Octagram used as a Codex page. Each
  # verb emits the matching request event, which the innermost enclosing
  # Codex handles; the page never needs to know which Codex that is.
  module Page
    def turn_to(page:, remember: true) = emit(Codex::TurnTo.new(page:, remember:))
    def turn_next  = emit(Codex::TurnNext.new)
    def turn_prev  = emit(Codex::TurnPrev.new)
    def turn_first = emit(Codex::TurnFirst.new)
    def turn_last  = emit(Codex::TurnLast.new)
    def back       = emit(Codex::Back.new)

    def consult(page:, on_cancel: nil, &block)
      emit(Codex::Consult.new(page:, on_cancel:, callback: block))
    end

    # Ends the consult that brought the user here. With none open, the
    # Answer keeps bubbling up, so an outer Codex or the App can handle it.
    def answer(value) = emit(Codex::Answer.new(value:))
  end
end
