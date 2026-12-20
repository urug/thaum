# frozen_string_literal: true

# Usage: bundle exec ruby examples/picker.rb
#
# Filter-as-you-type list selector, built on Select's filter: true. Type
# to narrow the list to fuzzy matches (the matched letters are
# underlined), up/down to move, Backspace to widen, Escape to clear the
# filter. Enter picks the highlighted language and quits, printing it.
# Escape with nothing typed quits without a pick.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

LANGUAGES = %w[
  Ruby Python Elixir Erlang Haskell OCaml Rust Go Crystal Zig
  JavaScript TypeScript CoffeeScript Lua Perl Raku Tcl
  C C++ Java Kotlin Scala Clojure Groovy
  Swift Dart Nim D Julia
  Lisp Scheme Racket Prolog SmallTalk Forth
].freeze

class HintBar
  include Thaum::Sigil

  def focusable? = false

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bar_bg)
    canvas.text(content: " type to filter   ↑/↓ navigate   enter picks   esc clears, then quits",
                fg: theme.bar_fg)
  end
end

class PickerApp
  include Thaum::App

  attr_reader :result

  def initialize
    @list   = Thaum::Select.new(items: LANGUAGES, filter: true)
    @hint   = HintBar.new
    @result = nil
  end

  def theme = Thaum::Themes::CATPPUCCIN_MOCHA

  def on_mount
    focus(@list)
  end

  # Select consumes Escape while there is a query to clear, so the App
  # only sees it once the filter is empty.
  def on_key(event)
    quit if event.key == :escape
  end

  def on_event(event)
    return unless event.is_a?(Thaum::Select::SelectedEvent)

    # event.index is LANGUAGES' own index, whatever the filter showed.
    @result = "#{event.item} (##{event.index + 1} of #{LANGUAGES.length})"
    quit
  end

  def partition
    vertical do
      region(height: :fill) { @list }
      region(height: 1)     { @hint }
    end
  end
end

if __FILE__ == $PROGRAM_NAME
  app = PickerApp.new
  Thaum.run(app)
  puts app.result if app.result
end
