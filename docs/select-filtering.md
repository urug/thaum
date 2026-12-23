# Filtering a Select

`Select.new(items:, filter: true)` lets the user type to narrow the list.
Typing keeps the items that fuzzily match the query (its characters appear in
order, ignoring case), best match first, and underlines the matched
characters, in the theme's `match_fg` except on the selected row. The top row shows the query after a
`/`, so the list gets one row less. A new query moves the cursor to the best
match. Backspace deletes the last character and Escape clears the query,
leaving the cursor where it was; with nothing typed, both bubble as they do
from a plain Select.

```ruby
@list = Thaum::Select.new(items: LANGUAGES, filter: true)

def on_event(event)
  return unless event.is_a?(Thaum::Select::SelectedEvent)

  LANGUAGES[event.index] # the item picked, whatever the filter showed
end
```

`SelectedEvent#index` and `Select#cursor` are always indexes into the items
you passed, never into the filtered rows. While a Select with `filter: true`
has focus, plain characters go into the query, so an App shortcut on a bare
letter won't fire; Ctrl and Alt chords on a
character still bubble. When nothing matches, the
list shows "no matches", `current` is `nil` and Enter emits nothing.
`Select#query` returns what was typed.

The matcher is `Thaum::FuzzyMatcher`, usable on its own:
`Thaum::FuzzyMatcher.new("rb").filter(names)` returns a `Result` (`index`,
`item`, `score`, `positions`) for each match, best first, and
`#match(text)` returns a `Match` (`score`, `positions`) or `nil`. Positions
index grapheme clusters, the units a Canvas draws, not screen columns.

