# frozen_string_literal: true

module Thaum
  module Codex
    # Request events: a page (or chrome) emits these to navigate the
    # innermost enclosing Codex. Thaum::Codex::Navigation builds them for you.
    TurnTo = Event.define(:page, :remember) do
      def initialize(page:, remember: true) = super
    end
    TurnNext  = Event.define
    TurnPrev  = Event.define
    TurnFirst = Event.define
    TurnLast  = Event.define
    Back      = Event.define
    Consult   = Event.define(:page, :on_cancel, :callback) do
      def initialize(page:, on_cancel: nil, callback: nil) = super
    end
    Answer = Event.define(:value)

    # Emitted upward after every turn, including answer and cancel returns.
    TurnedEvent = Event.define(:from, :to)
  end
end
