# Codex: pages in a region

A `Thaum::Codex` holds named pages in a fixed order and shows one at a time.
Include it in a class (it is an Octagram) and place an instance in a region like
any other Octagram; it can be the App's only region, one region among others, or
a page of another Codex. A class cannot be both a Codex and an App
(`Thaum::CodexInAppError`).

<!-- doc-test: codex-shop -->
```ruby
class Shop
  include Thaum::Codex

  pages order: OrderPage, customers: CustomerPicker      # classes, built with .new
  page(:invoice) { InvoicePage.new(db: @db) }            # block, run on the Codex

  def initialize(db:)
    @db     = db
    @title  = Thaum::Text.new(content: "Order")
    @status = Thaum::Text.new(content: "")
  end

  # Optional chrome around the current page; the default partition is the
  # current page alone.
  def partition
    vertical do
      region(height: 1)     { @title }
      region(height: :fill) { current_page }
      region(height: 1)     { @status }
    end
  end

  def on_turned(from:, to:) = @title.content = to.to_s.capitalize
end
```

A page is built on its first visit and kept, so it is the same object every
time it is shown and keeps its state. A page out of sight is unmounted: it gets
`on_unmount`, its timers stop, it can't schedule new ones while away, and it
gets `on_mount` again when it comes back.
Anything that must keep running belongs in the chrome or the App. The chrome
stays mounted while pages swap. When focus was inside the page you leave, it
moves into the page you arrive at, to the Sigil that last had focus there (or
its first focusable one); focus in the chrome stays in the chrome.

| Verb | Goes to |
|---|---|
| `turn_to(page: :name, remember: true)` | the named page |
| `turn_next` / `turn_prev` | the next / previous page in declaration order |
| `turn_first` / `turn_last` | the first / last page |
| `back` | the previous page in `history` |

Each verb returns the new page's name, or `nil` when it did not turn (already
there, at an end of the order, nothing to go back to). Turning past the last
page stops; declare `wraps_around` to wrap. `first_page?` and `last_page?` let
Next/Prev buttons disable themselves. `history` lists the pages left, oldest
first, up to 100; `turn_to(page:, remember: false)` turns without adding to it.
An undeclared name raises `Thaum::MissingPageError`. If the page you turn to
fails to show (its factory or `partition` raises), the error is logged and the
turn is undone: same page, same history, no `on_turned`, and the verb returns
`nil`. The Codex binds no keys.

**Pages navigate by events.** Any Sigil or Octagram can be a page as it is. To
navigate from inside one, `include Thaum::Codex::Navigation`, which
gives it the same verbs, each emitting a request event (`Thaum::Codex::TurnTo`,
`TurnNext`, `Back`, ...) that the innermost enclosing Codex handles. A page
reports anything else, such as a pick, with an ordinary event of its own, which
the Codex's `event_mapping` handles if it maps it; otherwise its `on_event`
passes it up to the App:

<!-- doc-test: codex-picker -->
```ruby
CustomerPicked = Thaum::Event.define(:name)

class CustomerPicker
  include Thaum::Octagram
  include Thaum::Codex::Navigation

  event_mapping Thaum::Select::SelectedEvent => :picked

  def initialize = @list = Thaum::Select.new(items: CUSTOMERS)
  def partition  = vertical { region(height: :fill) { @list } }

  private

  def picked(event)
    emit(CustomerPicked.new(name: event.item))
    back
  end
end
```

After every turn made once it is mounted, the Codex runs `on_turned(from:,
to:)`, then emits `Thaum::Codex::TurnedEvent(from:, to:)`; a turn before the
first mount only sets the start page. Map the event in your App (to
`:ignore_event` if you don't need it), or the App warns about an unhandled
event.
A turn made from `on_decree`, such as `turn_to(page: decree[:page])`, is
announced once the decree has reached every node, since nothing may emit
while a decree is being delivered.

Requests to the Codex are imperatives (`TurnTo`, `Back`); notifications are
past tense with an `Event` suffix (`TurnedEvent`).

**Name clashes.** Because you `include Thaum::Codex`, its public constants
(`TurnTo`, `TurnNext`, `TurnPrev`, `TurnFirst`, `TurnLast`, `Back`,
`TurnedEvent` and `Navigation`) are visible inside your Codex class,
and Ruby finds them before your top-level constants. If your app has its own
top-level `Back`, a bare `Back` inside the Codex class means
`Thaum::Codex::Back`; write `::Back` to reach yours. Those are the only
ones: Thaum keeps its other constants out of the modules you include
(`App`, `Codex`, `Layout`, `Octagram`, `Overlay` and `Sigil`), with one exception: an
App class sees `CLIPBOARD_WARN_BYTES` (from `Thaum::App`) the same way.
Including `Thaum::Codex::Navigation` in a page brings no constants with it.

