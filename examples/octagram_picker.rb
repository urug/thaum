# frozen_string_literal: true

# Usage: bundle exec ruby examples/octagram_picker.rb
#
# Demonstrates Thaum::Octagram by packaging a filter-as-you-type picker
# (TextInput + filtered list) as a single distributable component.
#
# The Picker Octagram:
# - declares its own partition (TextInput on top, filtered list below)
# - draws a rounded border behind its children (the Octagram render hook)
# - intercepts events bubbling up from its children:
#     :up/:down → forward to the internal list (App never sees them)
#     :escape   → emit Picker::CancelledEvent
#     SubmittedEvent → translate to Picker::SelectedEvent(value:)
#
# The App only knows about Picker::SelectedEvent and
# Picker::CancelledEvent. For the picker itself, Select's filter: true
# does this out of the box (see examples/picker.rb); this example builds
# it from a TextInput and a list to show how an Octagram packages several
# Sigils and translates their events.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

OCTAGRAM_PICKER_LANGUAGES = %w[
  Ruby Python Elixir Erlang Haskell OCaml Rust Go Crystal Zig
  JavaScript TypeScript CoffeeScript Lua Perl Raku Tcl
  C C++ Java Kotlin Scala Clojure Groovy
  Swift Dart Nim D Julia
  Lisp Scheme Racket Prolog SmallTalk Forth
].freeze

class FilteredList
  include Thaum::Sigil

  def initialize(source:, query_source:)
    @source       = source
    @query_source = query_source
    @cursor       = 0
    @cached_query = nil
    @cached_items = source
  end

  def focusable? = false

  def items
    q = @query_source.value
    return @cached_items if q == @cached_query

    @cached_query = q
    @cached_items = q.empty? ? @source : @source.select { |s| s.downcase.include?(q.downcase) }
    @cursor = @cursor.clamp(0, [@cached_items.length - 1, 0].max)
    @cached_items
  end

  def current   = items[@cursor]
  def cursor_up = (@cursor = [@cursor - 1, 0].max)

  def cursor_down
    last = [items.length - 1, 0].max
    @cursor = (@cursor + 1).clamp(0, last)
  end

  def render(canvas:, theme:)
    list = items
    canvas.fill(bg: theme.bg)
    list.each_with_index do |item, i|
      break if i >= canvas.height

      draw_row(canvas: canvas, item: item, i: i, theme: theme)
    end
  end

  private

  def draw_row(canvas:, item:, i:, theme:)
    row = canvas.row(i) or return

    sel = i == @cursor
    bg  = sel ? theme.selection    : theme.bg
    fg  = sel ? theme.selection_fg : theme.fg
    row.fill(bg: bg)
    row.text(content: " #{item}", fg: fg, bg: bg)
  end
end

class Picker
  include Thaum::Octagram

  SelectedEvent  = Thaum::Event.define(:value)
  CancelledEvent = Thaum::Event.define

  # Everything else (typing, modified arrows) goes on up to the App.
  key_mapping up:     :cursor_up,
              down:   :cursor_down,
              escape: :cancel

  event_mapping Thaum::TextInput::SubmittedEvent => :submitted

  attr_reader :input, :list

  def initialize(items:)
    @input = Thaum::TextInput.new
    @list  = FilteredList.new(source: items, query_source: @input)
  end

  def partition
    vertical do
      region(height: 1)     { @input }
      region(height: :fill) { @list }
    end
  end

  # Reserve a 1-cell ring around the children so the rounded border
  # the render hook draws underneath survives.
  def partition_inset = { top: 1, bottom: 1, left: 1, right: 1 }

  def render(canvas:, theme:)
    canvas.border(fg: theme.border, style: :rounded)
  end

  private

  def cursor_up = @list.cursor_up
  def cursor_down = @list.cursor_down
  def cancel = emit(CancelledEvent.new)

  # With nothing to pick, behave as if Submitted were unmapped: on_event
  # passes it on up as it came.
  def submitted(event)
    value = @list.current
    return on_event(event) unless value

    emit SelectedEvent.new(value: value)
  end
end

# Sits next to the Picker. Belongs to the App, not the Octagram —
# visible proof that the App composes the Picker alongside other
# sigils it owns. Updates when the user navigates inside the Picker,
# polling the Picker's exposed list state at render time.
class Notes
  include Thaum::Sigil

  def initialize(picker:)
    @picker = picker
  end

  def focusable? = false

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bg)
    inner = canvas.border(fg: theme.dim, style: :light)
    draw_header(canvas: inner, theme: theme)
    draw_state(canvas: inner, theme: theme)
  end

  private

  def draw_header(canvas:, theme:)
    canvas.text(content: "App-owned sigil",   y: 0, fg: theme.accent)
    canvas.text(content: "(not inside the",   y: 1, fg: theme.dim)
    canvas.text(content: " Picker Octagram)", y: 2, fg: theme.dim)
  end

  def draw_state(canvas:, theme:)
    cursor  = @picker.list.current || "—"
    matches = @picker.list.items.length
    canvas.text(content: "Query:    #{@picker.input.value.inspect}", y: 4, fg: theme.fg)
    canvas.text(content: "Matches:  #{matches}",                     y: 5, fg: theme.fg)
    canvas.text(content: "Cursor:   #{cursor}",                      y: 6, fg: theme.fg)
  end
end

class OctagramPickerApp
  include Thaum::App

  event_mapping Picker::SelectedEvent  => :picked,
                Picker::CancelledEvent => :quit,
                # Enter with no match: nothing to do; acknowledging it
                # silences the unhandled-event warning.
                Thaum::TextInput::SubmittedEvent => :ignore_event

  attr_reader :result

  def initialize
    @picker = Picker.new(items: OCTAGRAM_PICKER_LANGUAGES)
    @notes  = Notes.new(picker: @picker)
    @hint   = Thaum::Text.new(content: " type to filter   ↑/↓ navigate   enter picks   esc cancels",
                              bg: :bar_bg, fg: :dim)
    @result = nil
  end

  def theme = Thaum::Themes[:catppuccin_mocha]

  def on_mount
    focus(@picker.input)
  end

  def partition
    vertical do
      region(height: :fill) do
        horizontal do
          region(width: 42)    { @picker }
          region(width: :fill) { @notes }
        end
      end
      region(height: 1) { @hint }
    end
  end

  private

  def picked(event)
    @result = event.value
    quit
  end
end

if __FILE__ == $PROGRAM_NAME
  app = OctagramPickerApp.new
  Thaum.run(app)
  puts app.result if app.result
end
