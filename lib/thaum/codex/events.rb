# frozen_string_literal: true

module Thaum
  module Codex
    # Naming: a request is an imperative with no suffix (TurnTo, Back,
    # Answer); a notification is past tense with an Event suffix
    # (TurnedEvent). These are public API, and because Codex is included,
    # each one hides a same-named top-level constant inside a user's Codex
    # class (see codex.rb). Don't add more without updating
    # test/codex/test_constants.rb and the README.
    #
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
