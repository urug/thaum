# Key and event mappings

Say which keys a Sigil, Octagram or App handles by declaring them, instead of
writing a `case event.key` in `on_key`:

<!-- readme-test: mappings -->
```ruby
class CounterSigil
  include Thaum::Sigil

  key_mapping up:   :increment,
              down: :decrement

  def initialize
    @count = 0
  end

  def increment = @count += 1
  def decrement = @count -= 1

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bg)
    canvas.text(content: "Count: #{@count}", fg: theme.fg, align: :center)
  end
end

class CounterApp
  include Thaum::App

  key_mapping escape: :quit

  def initialize
    @counter = CounterSigil.new
  end

  def partition
    vertical { region(height: :fill) { @counter } }
  end
end
```

Run it with `CounterApp.run`. Up and Down change the count while the Sigil is
focused; Escape isn't mapped there, so it bubbles to the App, which quits.

## Spelling a key

- A **Symbol** is a named key: `up:`, `escape:`, `page_down:`, `f1:`. A named
  key is always a Symbol, so `"up" =>` raises.
- A **one-character String** is a literal key: `"q"`, `"/"`, `" "`. A single
  character has to be a String, so `q:` raises.
- A **longer String** is a chord: `"ctrl+s"`, `"alt+enter"`, `"shift+tab"`,
  `"alt++"` (Alt and the plus key). A chord has to be a String too: Ruby's
  hash shorthand turns `"ctrl+s": :save` into a Symbol, which raises.

Modifiers match exactly. `up:` fires on a bare Up and not on Ctrl-Up, so a
Sigil that maps `up:` and `"ctrl+up"` can give each its own mapped method.

Several keys can share a mapped method by using an Array as the key:

```ruby
key_mapping ["ctrl+s", "alt+enter"] => :submit
```

A chord the terminal can never deliver raises `Thaum::KeyMappingError` when the
class is loaded, with the reason. `ctrl+c` and `ctrl+z` are intercepted by Thaum (`ctrl+z` only where there is job control; see [Usage](../README.md#usage)). `ctrl+i`,
`ctrl+m`, `ctrl+h`, `ctrl+j` and `ctrl+[` arrive as Tab, Enter, Backspace, Enter
and Escape. `shift+` a printable key arrives as the shifted character, so map
`"Q"`, not `"shift+q"`. With a printable key, Ctrl combines only with letters, space and `\ ] ^ _`,
and Ctrl or Shift on Enter, Backspace and Escape never arrive. A control
character such as `"\t"` or `"\e"` never arrives as itself either; the error
names the spelling that does (`tab:`, `escape:`, `"ctrl+a"`, and `"alt+tab"`
for `"alt+\t"`), or says that even that can never arrive. A `nil` or empty key
raises, and so does a chord with modifiers but no key (`"ctrl+"`). Mapping the
same chord twice in one class raises too; a subclass may map a chord its parent
mapped, and its mapped method wins.

## Mapped methods

A mapping names its mapped method with a Symbol: an instance method, public or
private. The method gets the event if it takes any positional parameter, and
nothing otherwise; optional keywords are fine either way. A method that can be
called neither way raises when the app starts (see "A missing method" below). Anything but a Symbol in its place, a lambda included, raises
`Thaum::KeyMappingError` when the class loads.

```ruby
key_mapping up:   :move_up,
            "d" => :delete_item

def move_up = @cursor -= 1                          # no arguments
def delete_item(_event) = @items.delete_at(@cursor) # or the event
```

## Events

`event_mapping` is the same for events. The keys are event Classes or Modules,
matched with `is_a?`. When several match, the most specific wins: the key that
comes first in the event's ancestors, whatever order the entries are declared
in, and whether they're the class's own or its parent's. So a general entry
(`Thaum::Event => :anything`) gets only what no more specific entry maps. A
subclass overrides its parent's entry by mapping the same key, as with
`key_mapping`.

```ruby
event_mapping Thaum::TextInput::SubmittedEvent => :submit,
              Thaum::Button::PressedEvent      => :pressed

def submit(event) = save(event.value)
```

Keys, mouse input, pastes, ticks and resizes never reach `event_mapping`, so
mapping `KeyEvent`, `MouseEvent`, `PasteEvent`, `TickEvent` or `ResizeEvent`
raises with the hook to use instead (`key_mapping`, `on_mouse`, `on_paste`,
`on_tick`, `on_resize` on the App). A Codex handles its navigation requests (`TurnTo`,
`TurnNext`, `Back`, ...) before its `event_mapping` sees them.

The App's default `on_event` logs a warning for an event nothing handles, except
`TextInput::ChangedEvent`. The warning names the event's class and the shape of
its fields (`Thaum::TextArea::SubmittedEvent (value: String[14])`), never their
text, so what the user typed stays out of the log. To acknowledge one on purpose, map it to
`ignore_event`, a method every Sigil, Octagram and App has that does nothing:
`Thaum::Tabs::ActivatedEvent => :ignore_event`.

## What isn't mapped, and falling through

Input with no mapping goes to `on_key` or `on_event`, as it always did. A
Sigil's and an Octagram's defaults pass it up to the parent, so unmapped keys and
events bubble. An Overlay's default `on_key` still dismisses it on a plain
Escape and swallows every other key.

A mapped method that wants the unmapped behavior after all takes the event and
calls `on_key(event)` or `on_event(event)` itself: "do what I'd do if this
weren't mapped". `emit(event)` is different: it sends the event straight to the
parent, skipping this class's `on_key`, and it is also how a Sigil originates a
new event.

```ruby
class TodoList
  include Thaum::Sigil

  key_mapping up:    :move_up,
              down:  :move_down,
              enter: :open

  # At the top of the list there is nowhere to go: behave as if Up were
  # unmapped, so on_key bubbles it.
  def move_up(event) = @cursor.zero? ? on_key(event) : @cursor -= 1

  # At the bottom, hand Down straight to the parent.
  def move_down(event) = @cursor == @items.size - 1 ? emit(event) : @cursor += 1

  # OpenedEvent is your own event. Tell the parent what happened.
  def open = emit(OpenedEvent.new(item: @items[@cursor]))
end
```

## Where a mapping fires

A mapping applies where its class sits in the tree. On a Sigil it fires when the
Sigil is focused. On an Octagram it fires when a child passes the key up. On the
App it fires from anywhere, unless something closer claims the key first, and
not while an Overlay holds the keyboard, unless the overlay passes the key on.
At the App, Tab cycles focus first, then the App's mapping sees `:tab`. A Sigil
or Octagram that maps `:tab` takes the key and focus doesn't move, so don't,
unless that's what you want. A Member that maps `tab:` should leave Shift-Tab unmapped
so keyboard users can still leave it: `tab:` doesn't match Shift-Tab, which
bubbles and moves focus back.

Arrow keys reach a focus group (see [Focus](focus.md)) after the focused Sigil
and any plain Octagram between them have passed them up. An arrow the group
uses to move focus stops there, so an App or Octagram mapping for `:up`,
`:down`, `:left` or `:right` above a group fires only when the group can't
move that way. Built-in widgets pass an arrow on when they can't move
further, so a mapping above one fires when it is at its edge. A group class
that maps an arrow itself takes it, as any closer mapping does. **A group
that overrides `on_key` must call `super` for the keys it doesn't handle**,
or its arrows stop moving focus.


## Mapping or `on_key`

If you can list the keys, map them. If you can only describe them (any
printable character, any modifier, bindings that differ per instance), write an
`on_key`. They coexist: the mapping goes first, and `on_key` gets whatever it
doesn't take.

## A missing method

A mapped method has to be one the class defines, and one delivery can call:
with no arguments or with just the event. A missing method, or one that needs
more (`def act(a, b)`, `def act(event:)`), raises
`Thaum::MissingMappedMethodError` when the App starts and under the test
Harness. A node (Sigil, Octagram, overlay) first mounted mid-session in a
running app logs a warning instead, so one typo can't take the app down. A
parent's event entry for a key its subclass maps too is never called for the
subclass, so it isn't checked there.

## Including Thaum through your own module

`key_mapping` and `event_mapping` come from `include Thaum::Sigil` (or
Octagram, App, Overlay, Codex) in the class itself, the way `rerenders_on` and
`SomeApp.run` do. Ruby runs a module's `included` hook only for the class or
module that includes it directly, so a class that includes Thaum through a
module of your own doesn't get them. It still runs, with plain `on_key` and
`on_event`. To pass the declarations on, forward them from your module:

```ruby
module MyWidget
  include Thaum::Sigil

  def self.included(base) = base.extend(Thaum::Concerns::Mappings)
end
```

