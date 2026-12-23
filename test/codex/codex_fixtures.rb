# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# Shared pages and apps for the Codex tests.
module CodexFixtures
  # A page that prints its label and counts its lifecycle callbacks.
  class Label
    include Thaum::Sigil

    attr_reader :label, :mounts, :unmounts, :focuses

    def initialize(label)
      @label    = label
      @mounts   = 0
      @unmounts = 0
      @focuses  = 0
    end

    def on_mount   = (@mounts += 1)
    def on_unmount = (@unmounts += 1)
    def on_focus   = (@focuses += 1)

    def render(canvas:, theme:)
      canvas.text(content: "page:#{@label}", fg: theme.fg)
    end
  end

  # Three pages built from blocks so each is labelled by name.
  class Book
    include Thaum::Codex

    page(:one)   { Label.new("one") }
    page(:two)   { Label.new("two") }
    page(:three) { Label.new("three") }

    attr_reader :turns

    def on_turned(from:, to:)
      (@turns ||= []) << [from, to]
    end
  end

  class WrappingBook < Book
    wraps_around
  end

  # Records every non-Codex-request event it receives, so the App never warns.
  class BookApp
    include Thaum::App

    def change_context(hash) = update_context(hash)

    attr_reader :codex, :events, :chrome

    def initialize(codex)
      @codex  = codex
      @chrome = Label.new("chrome")
      @events = []
    end

    def partition
      vertical do
        region(height: 1)     { @chrome }
        region(height: :fill) { @codex }
      end
    end

    def on_event(event) = @events << event

    def turned_events = @events.grep(Thaum::Codex::TurnedEvent)
  end

  def run_book(codex = Book.new, cols: 30, rows: 6, &)
    Thaum::Test::Harness.run(BookApp.new(codex), cols:, rows:, &)
  end
end
