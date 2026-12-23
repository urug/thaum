```
╔═════════════════════════════════════════════════════╗
║  ████████┐ ██┐  ██┐  █████┐  ██┐   ██┐ ███┐   ███┐  ║
║  └──██┌──┘ ██│  ██│ ██┌──██┐ ██│   ██│ ████┐ ████│  ║
║     ██│    ███████│ ███████│ ██│   ██│ ██┌████┌██│  ║
║     ██│    ██┌──██│ ██┌──██│ ██│   ██│ ██│└██┌┘██│  ║
║     ██│    ██│  ██│ ██│  ██│ └██████┌┘ ██│ └─┘ ██│  ║
║     └─┘    └─┘  └─┘ └─┘  └─┘  └─────┘  └─┘     └─┘  ║
╚═════════════════════════════════════════════════════╝
```
> A Thaum is the basic unit of magical strength. It has been universally established as the amount of magic needed to create one small white pigeon or three normal-sized billiard balls. [*](#Footnotes)
>
> — Terry Pratchett

Compose full-screen TUI apps from a few parts:

- **App** — top-level container that owns layout, focus, and event handling
- **Layout** — the ability to partition a rect into regions with a vertical/horizontal split DSL (`region(height: 3)`, `region(width: :fill)`, …); App, Overlay and Octagram have one
- **Sigil** — focusable, renderable leaf component (`Text`, `TextInput`, `TextArea`, `Select`, `RadioGroup`, `MultiSelect`, `Button`, `ScrollView`, `Table`, `Spinner`, `ProgressBar`, `Checkbox`, `Tabs`, `StatusBar`, `Spacer`, `Rule`, `TreeView`, `LogView`)
- **Octagram** — packages Sigils and other Octagrams into one object, so they can go where one is expected (a Panel's child, a Codex page) or be reused; behavior and chrome are optional (stock: `Panel`, a titled border around one child; adjacent Panels share edges with `join:`, and a seam that ends mid-edge gets its T-junction)

Features:

- Buffer-diffing renderer with synchronized output (`\e[?2026h`)
- Truecolor with automatic degradation to 256 / 16 / no-color based on `$COLORTERM` and `$TERM`
- Themes (48 built-in palettes — Catppuccin, Tokyo Night, Rosé Pine, Gruvbox, Kanagawa, Nord, … — including `ansi_dark` and `ansi_light`, which draw in the terminal's own colors — and your own, registered by name)
- Event dispatch: keys (including non-ASCII UTF-8 input), bracketed paste, mouse (press/release/drag/move/scroll), ticks, resize, suspend/resume
- Key and event mappings: `key_mapping` and `event_mapping` bind keys (chords such as `"ctrl+s"` included, matched exactly) and event classes to methods. The keys are checked when the class loads, and the methods when the app starts.
- Hover support: an `on_mouse_leave` hook on every Sigil, called when the pointer moves onto another Sigil or empty space
- Pointer capture: the Sigil that gets a mouse press keeps that press's drag and release events wherever the pointer goes, with coordinates relative to its own rect (`mouse_captured?` says whether it holds one)
- Timers — `after(secs) { … }` / `every(secs) { … }` on any App, Sigil, or Octagram, cancelable and deterministic under test. A node's timers are cancelled when it unmounts, and a node out of the tree, or in its own `on_unmount`, schedules nothing (`after` / `every` warn and return a cancelled Timer), so schedule recurring ones in `on_mount`. A node not yet mounted may schedule, whether new or back in the tree and about to mount: its timers start when it mounts
- Safe output — control characters in drawn content render as visible placeholders (`␛`, `␉`, `␊`), so untrusted text can't inject escape sequences
- Focus with Tab/Shift-Tab cycling and overridable `focus_order`; focus groups (every Panel, by default) are one Tab stop each, with the arrow keys moving focus inside
- Background work via `Thaum::Action` (concurrent-ruby thread pool)
- Box-drawing junction merging — adjacent borders resolve to the correct corner/tee glyph automatically, across light/heavy/double weights
- Headless end-to-end testing via `thaum/test` — drive a real app with keys, mouse, ticks and resizes, no TTY
- Snapshot testing via `thaum/minitest`

## Installation

```bash
bundle add thaum
```

Or:

```bash
gem install thaum
```

Requires Ruby 3.2 or newer.

## Usage

The quickest start — `Thaum.app` builds and runs an app from a block, in place
of defining a named class. The block is an ordinary class body:

```ruby
require "thaum"

Thaum.app do
  key_mapping escape: :quit

  def partition
    vertical do
      region(height: :fill) { Thaum::Text.new(content: "Hello World!", align: :center) }
    end
  end
end
```

For a longer-lived app, define a class and start it with `.run`. `include
Thaum::App` adds a `.run` class method:

```ruby
require "thaum"

class HelloWorldApp
  include Thaum::App

  key_mapping escape: :quit

  def initialize
    @greeting = Thaum::Text.new(content: "Hello World!", align: :center)
  end

  def partition
    vertical { region(height: :fill) { @greeting } }
  end
end

HelloWorldApp.run
```

`Thaum.run(app)` remains the primitive — use it directly when an app needs constructor arguments, e.g. `Thaum.run(LogReaderApp.new(path))`.

Two keys are reserved and never reach a handler. **Ctrl-C** quits. **Ctrl-Z**
suspends: Thaum restores the terminal and stops its process group, and `fg` brings it
back with a full repaint. Raw mode turns off the terminal's own signal keys, so
Thaum handles both itself. Neither can be intercepted. Without job control
(no `SIGTSTP`, e.g. Windows) Ctrl-Z is delivered as an ordinary key
(`key: "z", ctrl: true`).

## Examples

The `examples/` directory has a runnable demo for every shipped sigil plus a few composed apps:

```bash
bundle exec ruby examples/hello_world.rb     # Thaum.app quick start
bundle exec ruby examples/counter.rb         # minimal app with a custom Sigil
bundle exec ruby examples/picker.rb          # Select with type-to-filter and fuzzy matching
bundle exec ruby examples/todo.rb            # TextInput + custom list + button
bundle exec ruby examples/stopwatch.rb       # on_tick driven
bundle exec ruby examples/progress_bar.rb    # bars with a label or percent centered over them
bundle exec ruby examples/scheduler.rb       # after / every timers
bundle exec ruby examples/mouse.rb           # click and scroll-wheel handling
bundle exec ruby examples/button_mouse.rb    # Button hover / pressed states
bundle exec ruby examples/checkbox.rb        # checkboxes, and Checkbox drawn as an on/off switch
bundle exec ruby examples/overlay.rb         # stacked confirm dialogs that return a result
bundle exec ruby examples/theme_picker.rb    # cycle the built-in themes
bundle exec ruby examples/layout_demo.rb     # nested Layout DSL + border junctions
bundle exec ruby examples/octagram_picker.rb # picker packaged as an Octagram
bundle exec ruby examples/keyed_sigils.rb    # sigil(key) keeps state across repartitions
bundle exec ruby examples/codex.rb           # pages, history, navigating by events
bundle exec ruby examples/panel.rb           # Panel borders, joined junctions, Tab between Panels, arrows inside
bundle exec ruby examples/tree_view_async.rb # TreeView children listed by a background Action
bundle exec ruby examples/scrollbar.rb       # scrollbars on ScrollView, Table, TreeView, LogView
bundle exec ruby examples/directory_tree.rb  # filesystem tree: icons, dotfiles, unreadable dirs and broken links
```

Per-sigil demos: `text.rb`, `text_input.rb`, `text_area.rb`, `select.rb`, `radio_group.rb`, `multi_select.rb`, `checkbox.rb`, `tabs.rb`, `spinner.rb`, `progress_bar.rb`, `scroll_view.rb`, `table.rb`, `status_bar.rb`, `log_view.rb`, `rule.rb` (`Button` is covered by `button_mouse.rb`).

The `Thaum.log` dev log console (`examples/log_reader.rb` + `examples/log_generator.rb`) is documented in [docs/logging.md](docs/logging.md).

## Key and event mappings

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

### Spelling a key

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
class is loaded, with the reason, so a mapping that could never fire doesn't
sit there silently. `ctrl+c` and `ctrl+z` are intercepted by Thaum (`ctrl+z` only where there is job control; see above). `ctrl+i`,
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

### Mapped methods

A mapping names its mapped method with a Symbol: an instance method, public or
private. The method gets the event if it takes any positional parameter, and
nothing otherwise; optional keywords are fine either way. A method that can be
called neither way (`def act(a, b)`, `def act(event:)`) raises
`Thaum::MissingMappedMethodError` when the app starts (see "A missing method"
below). Anything but a Symbol in its place, a lambda included, raises
`Thaum::KeyMappingError` when the class loads.

```ruby
key_mapping up:   :move_up,
            "d" => :delete_item

def move_up = @cursor -= 1                          # no arguments
def delete_item(_event) = @items.delete_at(@cursor) # or the event
```

### Events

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
`on_tick`, `on_resize`). A Codex handles its navigation requests (`TurnTo`,
`TurnNext`, `Back`, ...) before its `event_mapping` sees them.

The App's default `on_event` logs a warning for an event nothing handles, except
`TextInput::ChangedEvent`. The warning names the event's class and the shape of
its fields (`Thaum::TextArea::SubmittedEvent (value: String[14])`), never their
text, so what the user typed stays out of the log. To acknowledge one on purpose, map it to
`ignore_event`, a method every Sigil, Octagram and App has that does nothing:
`Thaum::Tabs::ActivatedEvent => :ignore_event`.

### What isn't mapped, and falling through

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

### Where a mapping fires

A mapping applies where its class sits in the tree. On a Sigil it fires when the
Sigil is focused. On an Octagram it fires when a child passes the key up. On the
App it fires from anywhere, unless something closer claims the key first, and
not while an Overlay holds the keyboard, unless the overlay passes the key on.
At the App, Tab cycles focus first, then the App's mapping sees `:tab`. A Sigil
or Octagram that maps `:tab` takes the key and focus doesn't move, so don't,
unless that's what you want. A Member that maps `tab:` should leave Shift-Tab unmapped
so keyboard users can still leave it: `tab:` doesn't match Shift-Tab, which
bubbles and moves focus back.

Arrow keys reach a focus group (see [Focus](#focus)) after the focused Sigil
and any plain Octagram between them have passed them up. An arrow the group
uses to move focus stops there, so an App or Octagram mapping for `:up`,
`:down`, `:left` or `:right` above a group fires only when the group can't
move that way. Built-in widgets pass an arrow on when they can't move
further, so a mapping above one fires when it is at its edge. A group class
that maps an arrow itself takes it, as any closer mapping does. **A group
that overrides `on_key` must call `super` for the keys it doesn't handle**,
or its arrows stop moving focus.

### Mapping or `on_key`

If you can list the keys, map them. If you can only describe them (any
printable character, any modifier, bindings that differ per instance), write an
`on_key`. They coexist: the mapping goes first, and `on_key` gets whatever it
doesn't take.

### A missing method

A mapped method has to be one the class defines, and one delivery can call:
with no arguments or with just the event. A missing method, or one that needs
more (`def act(a, b)`, `def act(event:)`), raises
`Thaum::MissingMappedMethodError` when the App starts and under the test
Harness. A node (Sigil, Octagram, overlay) first mounted mid-session in a
running app logs a warning instead, so one typo can't take the app down. A
parent's event entry for a key its subclass maps too is never called for the
subclass, so it isn't checked there.

### Including Thaum through your own module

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

## Layout

`partition` splits a rect with `vertical` (top to bottom) or `horizontal`
(left to right). Each `region` takes one size along that axis, `height:` in a
`vertical` and `width:` in a `horizontal`: an Integer, a percentage of the
parent (`"25%"`, rounded down), or `:fill`, a share of what the others leave.
`min:` and `max:` bound the result. A region's block returns a Sigil or
Octagram, or lays out further with its own `vertical` or `horizontal`.
To put several Sigils where one is expected, package them in an Octagram;
grouping alone is enough, with no handlers or `render`. Placing anything
else in a region raises `Thaum::LayoutError`: an Overlay (`summon` it
instead), an App, or a class that includes `Thaum::Layout` without
`Thaum::Octagram`.

```ruby
def partition
  vertical(gap: 1) do
    region(height: 3)     { @header }
    region(height: :fill) do
      horizontal(gap: 2) do
        region(width: "30%") { @list }
        region(width: :fill) { @preview }
      end
    end
  end
end
```

`gap:` leaves that many cells between each pair of regions. The gaps come out
of the parent first, so percentages and `:fill` share what is left. Nothing
draws in a gap: the cells show whatever the enclosing Octagram painted, or
stay blank. When the fixed sizes leave less room than the gaps want, every
gap shrinks to the same smaller size, down to 0, and a gap never pushes a
region further along than it would be without one.

`padding:` on a region insets its child from the edges of the region: an
Integer for every side, or a Hash of `top:`, `right:`, `bottom:` and `left:`
(a side left out is 0). The region keeps its size in the split; only the
child's rect shrinks. Nothing draws in the padding, so it shows the enclosing
Octagram's background (or stays blank directly under the App), and mouse
events there are handled as on any space no Sigil covers. When the region is
too small, the padding is cut to fit, top before bottom and left before right,
and the child gets what is left, down to 0.

```ruby
region(width: :fill, padding: { left: 2, right: 2 }) { @body }
```

`align:` on `vertical` or `horizontal` says where the regions sit when they
don't use the whole axis: when none is `:fill`, or `max:` holds a fill back.
A `vertical` takes `:top` (the default), `:center` or `:bottom`, a
`horizontal` takes `:left` (the default), `:center` or `:right`, and centering
rounds toward the start. The space left over is drawn by nothing, like a gap.
Regions that use the whole axis, or overflow it, stay where they are. To center
a fixed-size box:

```ruby
vertical(align: :center) do
  region(height: 5) do
    horizontal(align: :center) { region(width: 30) { @box } }
  end
end
```

`:content` sizes a region to what its Sigil wants: `region(height: :content)`
in a `vertical`, `region(width: :content)` in a `horizontal`. The region's
block runs before the split is sized, so it must return the Sigil or Octagram
itself, not lay out with `vertical` or `horizontal` (that raises
`Thaum::LayoutError`). A content-sized region is sized like a fixed size, plus
its padding, but never gets more than the fixed and percentage regions leave:
content-sized regions take that room in order, and `:fill` regions share what
is left after them. `min:` and `max:` bound it as they bound any size.

On the other axis, `width: :content` in a `vertical` (or `height: :content` in
a `horizontal`) narrows the region to what the Sigil wants, cut to the parent,
and the region's `align:` places it: `:left`, `:center` or `:right` in a
`vertical`, `:top`, `:center` or `:bottom` in a `horizontal`. That is the only
size a region takes on the other axis, and `align:` on a region needs it.

```ruby
vertical(gap: 1) do
  region(height: :content) { @intro }   # a wrapped Text, as many rows as it needs
  region(height: 1, width: :content, align: :center) { @ok }   # a Button, centered
  region(height: :fill) { @log }
end
```

A Sigil (or Octagram) says what it wants by defining `content_size(width:,
height:)`. It is offered the parent's size inside the region's padding and
returns `{ width:, height: }`, like `Canvas#measure`, with an Integer for each
axis it knows and `nil` for one it doesn't. An Octagram's answer is its whole
size, its `partition_inset` included. `Text` (its wrapped lines at the
offered width), `Button`, `Checkbox`, `Spinner` and `RadioGroup` (a row
per item) answer both axes; `TextInput`, `ProgressBar` and `Rule` answer one
row (a vertical `Rule` one column). A `Rule`'s own `align:` places its title
on the line and has nothing to do with a region's `align:`. A node without `content_size`,
or one that answers `nil` for the axis, is sized as a `:fill` there, and on
the other axis spans the parent.

## Focus

One Sigil has the keyboard at a time. Tab and Shift-Tab move focus, a click
focuses the Sigil it lands on, and `focus(sigil)` on the App moves it from
code. Tab follows the `focus_order` of the App, an Overlay or an Octagram
(an Array of its Sigils; without one, the order they are placed in) and
moves one Octagram at a time, so a `focus_order` keeps each Octagram's
Sigils together. `focus_next` and `focus_prev` walk the same order, one
Sigil at a time.

### Focus groups: Tab between panels, arrows inside

A **focus group** is an Octagram that is one Tab stop, with the arrow keys
moving focus among the Sigils inside it. Every `Panel` is one by default, so
Tab moves between Panels the way it does in lazygit or k9s:

```ruby
def initialize
  @themes_panel  = Thaum::Panel.new(child: @themes, title: "Themes")
  @account_panel = Thaum::Panel.new(child: @account_form, title: "Account")
end

def partition
  themes, account = @themes_panel, @account_panel
  horizontal do
    region(width: 20)    { themes }
    region(width: :fill) { account }
  end
end
```

Build a focus group once, in `initialize` or memoized (`@themes_panel ||=`),
not inside `partition`: a group built anew is a new object with no memory,
so it forgets its focus on every repartition and terminal resize.

- **Tab** leaves a group in one press, and entering it again lands on the
  Sigil last focused inside it, by Tab and Shift-Tab alike. Before the first
  visit, or once that Sigil has left the group or can't take focus, it lands
  on the group's `initial_focus`, which defaults to its first Sigil. A layer
  whose only stop is one group, such as a dialog that is one Panel, still
  Tabs through the group's Sigils.
- **Arrows follow the group's `partition`**: ↑/↓ move between the regions of
  a `vertical`, ←/→ between the regions of a `horizontal`, skipping regions
  with nothing focusable. A plain Octagram inside the group, such as
  `@account_form` above, is transparent: its own splits count. They don't
  depend on sizes, so a resize never changes where an arrow goes. There is
  no wrap: at the group's edge the arrow goes on up, to an enclosing group or
  to your mappings. Arrows with Ctrl, Alt or Shift never move focus.
- **Nesting.** Only a group with no group inside it is a Tab stop; a group
  holding groups is walked like a plain Octagram. An arrow goes to the
  innermost group first, and from its edge to the next group out.
- **Opting in and out.** `Panel.new(child: c, focus_group: false)` keeps a
  Panel as a border only, with each Sigil inside it a Tab stop of its own.
  Any Octagram class declares itself a group with `focus_group`, and a
  subclass opts back out with `focus_group false`. Like `key_mapping`, the
  declaration comes from including the Thaum module in the class itself (see
  "Including Thaum through your own module").

When the splits don't give the order you want, define `focus_order` on the
group or on an Octagram inside it: ↑/↓ then step through that list, and ←/→
pass through it to the splits around it. A `focus_order` on the App, an
Overlay or an Octagram holding groups only ranks the Tab stops. It never
changes the arrows inside a group, so reordering your panels doesn't turn
each one into a list.

To move focus with other keys, map them to methods that call
`move_focus(:up)`, `:down`, `:left` or `:right`. It moves focus the way that
arrow would and returns true if focus moved. When the innermost group can't
move that way it tries the next group out, up to the layer's root. On the
App it starts at the group around the focused Sigil, so one mapping covers
every stock Panel:

```ruby
class BrowserApp
  include Thaum::App

  key_mapping "j" => :focus_down, "k" => :focus_up

  def focus_down = move_focus(:down)
  def focus_up = move_focus(:up)
end
```

An Octagram's `move_focus` starts at that Octagram if it is a group, or at
the nearest group around it. From there it walks the groups nested inside it
as if they were plain Octagrams, so it moves inside a nested group when
there is room, and it returns false when focus isn't inside it. A key the focused Sigil takes (`j` in a
TextInput) never reaches the App's mapping, as with any mapping.

Built-in widgets pass an arrow on when they can't move further, wherever
they sit, so inside a group ↓ on the last item of a RadioGroup moves focus to
whatever is below it:

| Widget | Passes on |
|---|---|
| `Select`, `RadioGroup`, `MultiSelect`, `Table` | ↑/↓ on the first / last row, or with no rows |
| `TreeView` | ↑/↓ on the first / last visible node; ← on a collapsed top-level node, → on a leaf (otherwise ←/→ collapse, expand and step out or in) |
| `LogView`, `ScrollView` | an arrow when already scrolled to that edge |
| `TextArea` | ↑/↓ on the first / last visual row; ←/→ at the very start / end of the text |
| `TextInput` | ←/→ with the cursor at the start / end |

`Tabs` keeps its wrap. Page Up/Down, Home/End and arrows with Ctrl, Alt or
Shift still stop at the ends. Your own Sigil can do the same by emitting an
arrow it can't use, as `TodoList` does in "What isn't mapped, and falling
through". Holding an arrow down past the end of a list carries focus out of
it.

## Reactive attributes

A Sigil whose state changes off the input path (in a timer, an `Action` or a
parent's `on_tick`) has to request its own repaint. `rerenders_on` generates a
reader and a writer that calls `request_render` only when the value actually
changes:

```ruby
class Gauge
  include Thaum::Sigil

  rerenders_on :level   # gauge.level = 3 repaints; assigning 3 again does not

  def initialize = @level = 0

  def render(canvas:, theme:)
    canvas.text(content: "#" * @level, fg: theme.fg)
  end
end
```

`Text#content`, `ProgressBar#value`, `Spinner#frame` and `StatusBar#segments` are declared this way.

### Hover

The app repaints by itself after a key, a paste, and a mouse press, release,
drag or scroll, but not after a mouse `:move`: one arrives for every cell the
pointer crosses. Code that changes what is drawn in response to a `:move` has to
ask for the repaint, with a `rerenders_on` attribute or `request_render`. That
covers `on_mouse`, `on_mouse_leave`, an `on_event` handling something they
emitted, and a `repartition` made from any of them:

```ruby
class HoverLabel
  include Thaum::Sigil

  rerenders_on :hovered

  def on_mouse(event)
    self.hovered = true if event.action == :move
  end

  def on_mouse_leave = self.hovered = false

  def render(canvas:, theme:)
    canvas.text(content: "hover me", fg: hovered ? theme.accent : theme.fg)
  end
end
```

`Button` already does this.

### Drags and pointer capture

A mouse `:press` captures the pointer for the Sigil it hits (or the App, over
empty space). Until the `:release`, that Sigil gets every `:drag` and the
`:release`, wherever the pointer is. `event.x`/`event.y` stay relative to its rect,
so they can be negative or past its width and height: check them before you
treat a drag or release as "on" the Sigil. `on_mouse_leave` still fires when the
pointer crosses out, and no other Sigil gets hover or leave until the release.
`:move` and `:scroll` are routed by position as usual.

A capture ends early, with `on_mouse_leave` if the Sigil hadn't had one, when an
overlay opens or a `:move` or second `:press` shows that the release went
missing (say it happened in another window). A second button pressed during
the drag counts as that second `:press`. A Sigil whose overlay ends mid-drag,
or that leaves the tree, loses its capture too, but it doesn't get
`on_mouse_leave`: unmounting resets it. Either way the rest of the drag goes
nowhere.
`mouse_captured?` says whether a Sigil holds the capture now. `TextArea` uses it to
keep scrolling a selection drag held above or below its edge.

### Scrollbars

`ScrollView`, `LogView`, `TreeView` and `Table` draw a proportional scrollbar
inside their own rect when you ask for one with `scrollbar:`. Without it they
draw exactly as before.

```ruby
Thaum::ScrollView.new(rows: lines, scrollbar: :both)   # last column and last row
Thaum::LogView.new(scrollbar: true)                     # last column
Thaum::Table.new(headers:, rows:, scrollbar: true)      # beside the data rows only
Thaum::TreeView.new(roots:, scrollbar: true)
```

`true` and `:vertical` put the bar in the last column; `ScrollView` also takes
`:horizontal` (last row) and `:both`, which leaves the shared corner blank. The
bar takes its column or row from the content rather than drawing over it, and a
vertical bar replaces `ScrollView`'s ▲/▼ indicators.

The thumb's length is the visible share of the content, at least one cell, and
there is no thumb while everything fits. It sits flush with an end only when the
view is at that end. The track is drawn `│` (or `─`) in `theme.border` and the
thumb `█` in `theme.dim`, so the two stay apart without color.

A left press on the track pages one viewport toward the press. A press on the
thumb grabs it: dragging scrolls in proportion, with the grabbed cell staying
under the pointer, and because of pointer capture the drag keeps tracking after
the pointer leaves the bar, pinning the thumb at either end. A press the bar
takes keeps its drag and release, so it never starts a selection or picks a
row. In `Table` and `TreeView` the bar scrolls without moving the cursor, as
the wheel does in `TreeView`; the next key brings the cursor back into view.
In `LogView`, moving the thumb off the bottom pauses following and moving it
back resumes it.

A Sigil of your own can draw one too: keep a `Thaum::Scrollbar.new(axis:
:vertical)`, call its `render(canvas:, rect:, theme:, extent:)` after drawing
your content, and offer it each mouse event first with
`on_mouse(event, extent:) { |offset| ... }`, which returns true when the bar
took the event. `Thaum::Scrollbar::Extent.new(offset:, content:, viewport:)`
is all it needs to know: the first row shown, how many rows there are, and how
many fit.

## Colors and theme tokens

A Sigil option that takes a color, such as `Spacer.new(bg:)`, accepts a theme
token or a raw color. A token names one of a `Theme`'s colors, such as
`:bar_bg` or `:error_fg`. Tokens are looked up in the current theme on every
render, so switching themes recolors them. A raw color is a `"#rrggbb"` String
or a `["#rrggbb", :ansi_name]` pair, where the ANSI name is used at 16 colors.
`LogView#append(style:)` takes a `Rendering::Style`, or a token used as the
foreground, and so does each run of a styled line
(`append([["WARN ", :warning_fg], ["slow", nil]])`). A Text over a colored surface can match it with `bg:` (e.g.
`Text.new(content: "Ready", bg: :bar_bg)`), and `fg:` sets its text color;
`fg: :bar_fg` is the color `StatusBar` and `Tabs` use for text on `bar_bg`.
A theme that doesn't set `bar_fg` gets its `fg`.

`Canvas` and `Rendering::Style` have no theme, so they only take raw colors.
There, a Symbol is an ANSI color name (`Style.new(fg: :red)`). In a Sigil
option a Symbol is always a token, and anything else, `:red` included, raises
`ArgumentError` when the Sigil is built.

A Sigil of your own can follow the same rule:

```ruby
def initialize(fg: nil)
  @fg = Thaum::Theme.check_color!(fg, name: "Badge fg:") # raises on a typo, once
end

def render(canvas:, theme:)
  canvas.text(content: "new", fg: theme.resolve(@fg) || theme.accent)
end
```

### Custom themes

`Thaum::Theme.new` takes ten colors. The other tokens are optional, and each
one you leave out is copied from another token when the theme is built:

| Token | Copied from |
| --- | --- |
| `hover` | `selection` |
| `success_fg`, `warning_fg`, `error_fg`, `info_fg` | `accent` |
| `muted_fg`, `disabled_fg` | `dim` |
| `bar_fg` | `fg` |
| `match_fg` | `accent` |

`Thaum::Theme.tokens` lists every token, in declaration order.

The copy happens once. A `Theme` holds a color for every token, and `with`
changes only the tokens you name, so `theme.with(fg: "#ffffff")` keeps the
old `bar_fg`. When you change a token, also pass the ones that should follow it:

```ruby
theme = Thaum::Themes[:nord]
lighter = theme.with(fg: "#ffffff", bar_fg: "#ffffff")
```

### Built-in themes

Each is picked by name, as in `Thaum::Themes[:tokyo_night]`:

| Family | Names |
| --- | --- |
| Catppuccin | `catppuccin_mocha`, `catppuccin_macchiato`, `catppuccin_frappe`, `catppuccin_latte` |
| Tokyo Night | `tokyo_night`, `tokyo_night_moon`, `tokyo_night_day` |
| Rosé Pine | `rose_pine`, `rose_pine_moon`, `rose_pine_dawn` |
| Kanagawa | `kanagawa_wave`, `kanagawa_dragon`, `kanagawa_lotus` |
| Nightfox | `nightfox`, `dayfox`, `dawnfox`, `duskfox`, `nordfox`, `terafox`, `carbonfox` |
| Ayu | `ayu_dark`, `ayu_mirage`, `ayu_light` |
| Gruvbox | `gruvbox_dark`, `gruvbox_light`, `gruvbox_material_dark`, `gruvbox_material_light` |
| Solarized | `solarized_dark`, `solarized_light` |
| Everforest | `everforest_dark`, `everforest_light` |
| One | `one_dark`, `one_light` |
| GitHub | `github_dark`, `github_light` |
| Night Owl | `night_owl`, `light_owl` |
| Flexoki | `flexoki_dark`, `flexoki_light` |
| ANSI | `ansi_dark` (the default), `ansi_light`: the terminal's own colors |
| Others | `dracula`, `iceberg_dark`, `material`, `monokai`, `nord`, `oxocarbon`, `palenight` |

Each theme's colors come from its official palette, credited in its file
under `lib/thaum/themes/`. Where a color failed Thaum's contrast rules it was
replaced by another of the palette's colors or lifted in lightness, keeping
its hue, with a comment saying so.

### Registering themes

`Thaum::Themes.register` adds themes by name, next to the built-ins. Each
value is a Hash of colors, as `Theme.new` takes them, or a built `Theme`:

```ruby
Thaum::Themes.register(
  harbor: {
    bg: "#0f1a24", fg: "#d6e2ec", accent: "#4fb3d9", border: "#2a3a48",
    dim: "#5b6d7c", selection: "#1f3142", selection_fg: "#ffffff",
    pressed: "#0a131b", input_bg: "#13212d", bar_bg: "#0a131b"
  },
  harbor_bright: Thaum::Themes[:nord].with(accent: "#ffb454", match_fg: "#ffb454")
)

class MyApp
  include Thaum::App

  def theme = Thaum::Themes[:harbor]
end
```

`Themes[name]` returns a registered theme, `Themes.names` lists the built-ins
alphabetically and then yours in the order you registered them, and
`Themes.to_h` returns them all by name. A Hash with String keys works too, so
a palette of hex colors read from YAML or JSON can be passed as it is. A
named color arrives from there as a String (`"blue"`) and raises: turn it
into a Symbol (`:blue`) first.

Every theme is checked when it is registered: a missing or unknown token, a
value that isn't a color the renderer can draw,
text that doesn't contrast enough with its background (see
`Themes::CONTRAST_RULES`), or a name that is already taken, a built-in's
included, raises `ArgumentError` naming the theme. A call that raises
registers none of its themes.

`Themes.unregister(name)` removes a theme you registered, for a test that
registers one to call in its teardown. Built-in themes can't be removed.

Each built-in theme is a file under `lib/thaum/themes/` that makes the same
`register` call.

### Themes in the terminal's own colors

`ansi_dark`, the default theme, and `ansi_light` use no hex. Their colors are
the terminal's 16 named colors and `:default`, so an app matches however the
user has themed their terminal. `fg` and `bg` are `:default`, the terminal's
own text and background. `ansi_dark` uses the bright colors (`:bright_blue`
accent), which read better on a dark background, and `ansi_light` the normal
ones (`:blue` accent). An app that defines no `theme` gets `ansi_dark`; to keep
a hex palette, define one: `def theme = Thaum::Themes[:catppuccin_mocha]`.

The terminal picks the actual colors, so nothing can tell how far apart two of
them are. Highlighted state (a selected row, the active tab, a hovered or
focused Button, a focused Panel's border) is drawn as reverse video instead,
at every color depth, as hex themes already are at 16 colors. A selected row is
`selection_fg` on `selection`, both `:default`: the terminal's own colors,
swapped. The renderer reverses any highlighted cell whose fg or bg is a named
color, so a theme of your own in named colors gets the same treatment.
Because `selection` and `hover` are `:default`, the same as `bg`, they show
only through that reverse video: a `Text` or `Spacer` with `bg: :selection`
or `bg: :hover`, which draws no highlight, looks like plain background in
these themes.

`Themes::CONTRAST_RULES` only checks hex colors, so it never rejects a pair
that has a named color in it.

## Filtering a Select

`Select.new(items:, filter: true)` lets the user type to narrow the list.
Typing keeps the items that fuzzily match the query (its characters appear in
order, ignoring case), best match first, and underlines the matched
characters in the theme's `match_fg`. The top row shows the query after a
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
letter won't fire; Ctrl and Alt chords still bubble. When nothing matches, the
list shows "no matches", `current` is `nil` and Enter emits nothing.
`Select#query` returns what was typed.

The matcher is `Thaum::FuzzyMatcher`, usable on its own:
`Thaum::FuzzyMatcher.new("rb").filter(names)` returns a `Result` (`index`,
`item`, `score`, `positions`) for each match, best first, and
`#match(text)` scores one text. Positions count grapheme clusters, so
they line up with the columns a Canvas draws.

## Keeping a Sigil across partitions

`partition` runs again on every resize, resume and `repartition`, and Thaum
matches the old tree to the new one by object identity. A Sigil built inline
(`region { Thaum::TextInput.new }`) is a new object each pass, so the old one
is unmounted: typed text, the cursor, focus and timers are lost. Wrap it in
`sigil(key)`, available in any App, Overlay or Octagram:

```ruby
def partition
  horizontal do
    region(width: 10) { sigil(:save) { Thaum::Button.new(label: "Save") } }
    region(width: :fill) { sigil(:name) { Thaum::TextInput.new } } if editing
  end
end
```

The block runs once per key in that node, and every later pass gets the same
instance back. It doesn't run again, so change the Sigil afterwards through its
writers (or `rerenders_on`), not by editing the block: `Select#items=`,
`Table#rows=` and `ScrollView#rows=` swap in a new list and keep the cursor or
scroll position within it. Without a block, `sigil(key)` only looks the
instance up, so a handler can read
`sigil(:name).value` without keeping its own instance variable. A key that
hasn't been built yet raises `KeyError`. Keys are scoped to the
node that calls `sigil`: the same key in two Octagrams gives two instances.
Regions shown at the same time need distinct keys: one instance can't fill two
regions, so placing it twice raises `Thaum::LayoutError`. A
key a pass leaves out keeps its instance, so `:name` above comes back with its
text when `editing` is true again. Call `forget(key)` and then `repartition`
to drop it and build a fresh one, for example to reset a form. Keys are never
pruned automatically, so per-record keys like `sigil([:row, id])` need a
`forget` when that record goes away. A class that defines its own `sigil`
method (an `attr_reader :sigil`, say) shadows the helper, so rename that
attribute.

## Undo in a TextArea

`TextArea` keeps an undo history of its edits. Ctrl-_ undoes, and most
terminals send the same byte for Ctrl-/ and Ctrl-- (readline's undo keys), so
those undo too. Ctrl-Y redoes, and so does Ctrl-Alt-_ (Emacs's `C-M-_`).
Ctrl-Z can't undo, because Thaum reserves it to suspend the app.

These edits each make one undo step:

- A run of typed characters. The run ends at a cursor move (keys or mouse), at
  a pause of more than a second, at a line break, or at a different kind of
  edit.
- A run of Backspaces, or of Deletes, which can cross line breaks.
- Each line break, paste, cut, and edit that replaces a selection.

Undo puts the text back with the cursor and selection the edit found, so
undoing a cut selects the text again. Redo moves the cursor to where the edit
left it. A new edit clears what there was to redo. The history keeps the last
100 steps. A step holds only the lines it changed, so a long session doesn't
make it grow past that. Assigning `value=` (or calling `clear`) replaces the
document and empties the history. Undo and redo emit no event, because an edit
doesn't either.

Apps can call `undo`, `redo`, `can_undo?` and `can_redo?`. `undo` and `redo`
return `false` when there's nothing to do. To bind other keys, pass
`undo_keys:` and `redo_keys:` (an empty list lets the keys bubble):

```ruby
Thaum::TextArea.new(undo_keys: [Thaum::KeyEvent.new(key: :f2)],
                    redo_keys: [Thaum::KeyEvent.new(key: :f3)])
```

## Text fields: placeholder, password and validation

`TextInput` takes keywords for the things a form field needs, and works as
before without them:

```ruby
Thaum::TextInput.new(placeholder: "Ada Lovelace", max_length: 30)

pin = Thaum::TextInput.new(
  placeholder: "4 to 6 digits",
  mask: "*",                  # password mode
  accept: /\d/,               # typing and pasting add digits only
  max_length: 6,
  validate: ->(v) { "needs at least 4 digits" if v.length < 4 }
)
pin.valid? # => false
pin.error  # => "needs at least 4 digits"
```

- `placeholder:` is drawn in `theme.muted_fg` while the value is empty. It is
  never part of `value`. `placeholder=` changes it.
- `mask:` draws one copy of a single-column character for each grapheme
  cluster in place of the value, so a wide character doesn't show as wider.
  `value` still returns the real text. `inspect`, `pp`, and the events the
  field emits print `[masked]` in place of the value, so a password doesn't
  reach the "unhandled event" warning or a debug print. `mask = nil` shows the
  text, for a show-password toggle.
- `accept:` is a Regexp, or anything that responds to `call`, tested against
  each grapheme cluster typed or pasted. A typed character it rejects is
  ignored, and a paste keeps only the clusters it accepts.
- `max_length:` caps the value at that many grapheme clusters. Typing stops
  there, and a paste is cut to fit.
- `validate:` gets the whole value and returns `nil` or `true` when it is
  valid, a String saying why when it isn't, or `false` for invalid with no
  reason. `valid?` and `error` ask it about the current value, and an invalid
  value is drawn in `theme.error_fg`. It runs on every call and render, so it
  can compare against another field (a password confirmation) but should be
  cheap.

`accept:` and `max_length:` only guard typing and pasting. A value the program
sets (`new(value:)`, `value=`, `clear`) is kept as given, and `validate:` is
what judges it.

Every edit that changes the value emits `TextInput::ChangedEvent` with the
new `value`: a typed character, Backspace, Delete or a paste. A key that
changes nothing, `new`, `value=` and `clear` emit nothing, as `Checkbox` emits only for
a toggle the user made. Enter still emits `SubmittedEvent`, valid or not.
The default `App#on_event` ignores `TextInput::ChangedEvent`, because it fires
on every keystroke, so an App only hears about edits when it asks. Other
unhandled events, `Checkbox::ChangedEvent` included, still warn. To hear about
edits, map the event, as `examples/text_input.rb` does:

```ruby
event_mapping Thaum::TextInput::ChangedEvent => :show_pin_status

def show_pin_status = @status.content = @pin.error.to_s
```

## Copying to the clipboard

`App#copy_to_clipboard(text)` asks the terminal to put `text` on the system
clipboard, using the OSC 52 escape sequence. Because it travels in the
terminal's output stream, it works over SSH too. It returns `false`, and sends
nothing, when the app isn't running yet. Otherwise it returns `true` once the
sequence is written. OSC 52 has no reply, so `true` doesn't mean the copy
landed. `TextArea` copy and cut only emit `TextArea::CopiedEvent`, so wiring
them to the clipboard is one mapping:

```ruby
event_mapping Thaum::TextArea::CopiedEvent => :copy_text

def copy_text(event) = copy_to_clipboard(event.text)
```

The terminal decides whether the copy lands, and Thaum can't tell whether it
did:

- Not every terminal supports OSC 52, and some turn it off by default or ask
  first (iTerm2, for one, has a setting that lets apps access the clipboard).
- Terminals cap how much they accept, and a payload over the cap may be cut
  short or dropped. Base64 makes it a third larger than the text. When the
  base64 is over `Thaum::App::CLIPBOARD_WARN_BYTES` (100,000 bytes, about
  75 KB of text), Thaum still sends it but warns through its log (or stderr
  when there's no log). Small selections are fine; for megabytes, write a file
  instead.
- Inside tmux (`$TMUX` is set), Thaum asks tmux on the first copy how it is
  set up, and sends the sequence one way, never both:
  - With `set -g set-clipboard on`, it sends plain OSC 52. tmux keeps a copy
    as a paste buffer and forwards it to the outer terminal.
  - Otherwise, with `set -g allow-passthrough on` (or `all`), it wraps the
    sequence in tmux's DCS passthrough, which reaches the outer terminal but
    leaves tmux's buffers alone.
  - With neither (tmux's defaults are `external` and `off`), it sends plain
    OSC 52, which tmux drops, and warns once.

  The settings are read once per run, so restart the app after changing them.

## Codex: pages in a region

A `Thaum::Codex` holds named pages in a fixed order and shows one at a time.
Include it in a class (it is an Octagram) and place an instance in a region like
any other Octagram; it can be the App's only region, one region among others, or
a page of another Codex. A class cannot be both a Codex and an App
(`Thaum::CodexInAppError`).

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
navigate from inside one, optionally `include Thaum::Codex::Navigation`, which
gives it the same verbs, each emitting a request event (`Thaum::Codex::TurnTo`,
`TurnNext`, `Back`, ...) that the innermost enclosing Codex handles. A page
reports anything else, such as a pick, with an ordinary event of its own, which
goes on to the Codex's `event_mapping`, then its `on_event`, and up to the
App:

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

After every turn the Codex runs `on_turned(from:, to:)`, then emits
`Thaum::Codex::TurnedEvent(from:, to:)`. Like `Tabs::ActivatedEvent` it is
emitted whether or not anyone listens, so map it in your App, for instance to
`:ignore_event` as `examples/codex.rb` does, or the App warns about an
unhandled event.
A turn made from `on_update`, such as `turn_to(page: context[:page])`, is
announced once the context has reached every node, since nothing may emit
during an update.

The names follow one rule: a request a page sends to the Codex is an imperative
with no suffix (`TurnTo`, `Back`), and a notification of
something that already happened is past tense with an `Event` suffix
(`TurnedEvent`).

**Name clashes.** Because you `include Thaum::Codex`, its public constants
(`TurnTo`, `TurnNext`, `TurnPrev`, `TurnFirst`, `TurnLast`, `Back`,
`TurnedEvent` and `Navigation`) are visible inside your Codex class,
and Ruby finds them before your top-level constants. If your app has its own
top-level `Back`, a bare `Back` inside the Codex class means
`Thaum::Codex::Back`; write `::Back` to reach yours. Those are the only
ones: Thaum keeps its other constants out of the modules you include
(`Codex`, `Octagram`, `Layout`, `App` and `Sigil`), with one exception: an
App class sees `CLIPBOARD_WARN_BYTES` (from `Thaum::App`) the same way.
Including `Thaum::Codex::Navigation` in a page brings no constants with it.

## Overlays: dialogs on top

An overlay is a layer above the App: a confirm dialog, a picker, a menu. It is
laid out like the App, handed the whole screen, and wherever its `partition`
places nothing the layer below shows through. `summon` opens one on top of
whatever is open, and the block says what to do with the result:

```ruby
class ConfirmOverlay
  include Thaum::Overlay

  def initialize(question)
    @text = Thaum::Text.new(content: question)
  end

  # Escape isn't mapped, so it falls through to the default on_key, which
  # dismisses the dialog.
  key_mapping "y" => :answer_yes,
              "n" => :answer_no

  # It holds nothing focusable, so it says it takes the keyboard.
  def focusable? = true

  def partition
    centered(width: 30, height: 3, press: :dismiss, style: :dim) { @text }
  end

  private

  def answer_yes = conclude(true)
  def answer_no = conclude(false)
end

summon(ConfirmOverlay.new("Delete?")) do |on|
  on.conclude { |yes| delete_file if yes }
  on.dismiss  { status("Cancelled") }
end
```

- **Ending.** The overlay ends itself with `conclude(value)`, which runs the
  `on.conclude` block with the value, or `dismiss`, which runs `on.dismiss`.
  `conclude` is private: only the overlay's own methods call it, since the
  value comes from what the user did in it. Anything may call `dismiss`, so
  code outside the overlay that wants it gone dismisses it.
  Overlays stack: one summoned from inside another opens above it. Ending an
  overlay first dismisses the overlays it and its Sigils summoned, newest
  first, and leaves the others. An overlay whose opener (the Sigil or
  Octagram that summoned it) leaves the tree is dismissed too.
- **Keys.** An overlay holding a focusable Sigil takes the keyboard when it
  opens and gives it back when it ends, to the Sigil that had it. It focuses
  its `initial_focus`, unless its own `on_mount` focused a Sigil. Override
  `focusable?` to return true for an overlay that holds no focusable Sigil
  but answers keys itself, like the dialog above, or false for one that
  leaves the keyboard below it, such as an autocomplete list. Tab cycles
  inside the overlay holding the keyboard. Keys its Sigils leave unhandled
  stop at the overlay (its `key_mapping`, then its `on_key`), so the App's
  shortcuts don't fire under a dialog. To pass one on, `emit` it: it goes to
  the opener's `key_mapping`, then its `on_key`, then up the opener's chain.
  Emitting Enter from a dialog a Button summoned presses that Button again, so
  pass on only the keys the opener should see. A plain Escape that reaches the
  overlay dismisses it, so a `key_mapping` that leaves Escape unmapped keeps
  that for free. **An `on_key` override must call `super` for the keys it
  doesn't handle**, or Escape stops dismissing it.
- **Mouse.** Every mouse event goes to the top overlay, and a press on space
  it leaves empty goes to the overlay's `on_mouse`, where it stops.
  `backdrop(height:, press:)` reserves space the same way `region` does but
  holds nothing, so the layer below shows through. `press:` says what the
  mouse does there:

  | `press:` | Mouse events there | A press there |
  |---|---|---|
  | `:block` (default) | are eaten | is eaten |
  | `:dismiss` | are eaten | dismisses the overlay, then is eaten |
  | `:pass` | go to the layer below | goes to the layer below |
  | `:dismiss_and_pass` | go to the layer below | dismisses the overlay, then goes to whatever is underneath |

  Dialogs want `:dismiss`, so a click beside the dialog dismisses it without
  also pressing what's underneath. Menus want `:dismiss_and_pass`, so one
  click elsewhere dismisses a chain of submenus and lands where it was aimed. A
  drag pressed through a passing backdrop stays with what it pressed.
  `style: :dim` shows the layer below a backdrop dimmed (the terminal's
  faint attribute), so a dialog stands out from what it covers; the default,
  `style: nil`, leaves it untouched. Every layer below is dimmed, other
  overlays included, but never the overlay's own content.
  `centered(width:, height:, press:, style:)` lays its block out in the middle of
  the screen with a backdrop on every side; a size larger than the screen is
  laid out at the screen's size.
- **Next to something.** `below(anchor, width:, height:, press:, style:)`,
  `above(...)` and `beside(...)` lay the block out next to an anchor (a
  Sigil, an Octagram, or a `Rect` for a row that isn't a Sigil), with a
  backdrop all around that defaults to `:dismiss_and_pass`, as a dropdown or
  menu wants. Each goes to the other side when its own has less room than
  `height` (or `width`, for `beside`) and the other has more, is shifted
  along the anchor's edge to stay on screen, and is cut to the room there
  is. Sizes are Integers. When a repartition moves the anchor, or a resize
  changes the screen, the overlay is placed again; when the anchor leaves
  the tree, or the overlay it sits in ends, the overlay is dismissed.

  ```ruby
  def partition
    below(@field, width: 20, height: 6) { @choices }
  end
  ```
- **Everything else.** Overlays tick, get `on_update` contexts after the App,
  and are laid out again on resize. Events an overlay passes on with `emit`
  bubble to its opener. `summon` called from a lifecycle callback or during a
  repartition waits until the App has settled, so it can return before the
  overlay is open. An overlay whose `partition` raises, or whose
  `focus_order` is invalid, doesn't open: `summon` raises the error when it
  opens the overlay at once, and logs it when the summon waited (at
  startup, it raises). A summon that waited opens nothing, with a warning,
  if what summoned it has left the screen by then, as a Sigil summoning
  from its own `on_unmount` has.

`examples/overlay.rb` is a dialog with buttons that asks again on top of
itself.

## Testing

### End-to-end: `Thaum::Test::Harness`

`require "thaum/test"` gives you a headless harness that drives a real app
through the real run loop with no TTY and no background threads (a fake
terminal, a synchronous event queue, and `Action`s run inline). As in production,
an `Action` that raises is reported (to stderr, or the log when one is active)
and not raised into the handler that called it. Push input, then assert on the
rendered screen and the app's state:

```ruby
require "minitest/autorun"
require "thaum"
require "thaum/test"

class CounterApp
  include Thaum::App

  key_mapping "+" => :increment,
              escape: :quit

  attr_reader :count

  def initialize
    @count = 0
    @label = Thaum::Text.new(content: "0")
  end

  def partition
    vertical { region(height: :fill) { @label } }
  end

  private

  def increment = @label.content = (@count += 1).to_s
end

class CounterAppTest < Minitest::Test
  def test_plus_increments_and_escape_quits
    Thaum::Test::Harness.run(CounterApp.new, cols: 20, rows: 3) do |h|
      h.type("++")
      assert_equal 2, h.app.count
      assert_includes h.text, "2"

      h.key(:escape)
      refute h.running?
    end
  end
end
```

Drive it with `key(:enter, ctrl: false, alt: false, shift: false)`, `type("text")`,
`mouse(action: :press, button: :left, x:, y:)`, `paste("text")`, `tick(delta: 0.1)`,
and `resize(cols, rows)`. Inspect with `text` (the screen as plain text), `buffer`,
`frames` (the number of paints so far), `focused`, `app`, `running?`,
`clipboard_writes` (the texts passed to `copy_to_clipboard`, oldest first) and
`suspensions` (suspends such as a Ctrl-Z press, simulated as an immediate
resume, so the test process is never stopped). Timers
(`after`/`every`) advance only on `tick`, so they're deterministic under test. The
block form restores the global `Thaum::Action` queue and pool when it exits. If
you use `Harness.new` instead, call `close` yourself.

When an assertion fails inside `Harness.run`, the failure message lists the
inputs sent so far (the latest 50) and the screen at that moment:

```
Expected "2" to include "5".

Steps (3):
  1. type "++"
  2. tick 0.1 (t=0.1)
  3. tick 0.1 (t=0.2)
Screen (10x3):
2
```

Passing runs print nothing extra, and skips and other errors are left alone.
`steps` returns the same log as an Array, and `failure_report` the whole text, if
you drive a `Harness.new` yourself.

### Unit-level: snapshots

To test a single Sigil's rendering in isolation, render it into a `Buffer` and
snapshot it:

```ruby
require "minitest/autorun"
require "thaum"
require "thaum/minitest"

class MySigilTest < Minitest::Test
  def test_renders_greeting
    buffer = Thaum::Rendering::Buffer.new(width: 20, height: 3)
    canvas = Thaum::Rendering::Canvas.new(buffer: buffer, rect: Thaum::Rect.new(x: 0, y: 0, width: 20, height: 3))
    Thaum::Text.new(content: "Hello!").render(canvas: canvas, theme: Thaum::Themes::DEFAULT)
    assert_snapshot(actual: buffer.to_text_snapshot, name: "my_sigil/greeting")
  end
end
```

`actual:` is a String. Use `buffer.to_text_snapshot` for plain text or `buffer.to_ansi_snapshot` to include colors and styles. The first run writes `test/snapshots/my_sigil/greeting.txt` (`.ans` if the string contains ANSI escapes) and passes with a warning. Re-run with `UPDATE_SNAPSHOTS=1` to refresh existing snapshots. To snapshot a whole screen mid-test, pass `harness.text`.

`require "thaum/minitest"` mixes `assert_snapshot` into every `Minitest::Test`. To add it to another class, `include Thaum::Test::SnapshotMatcher`.

## Development

```bash
bin/setup       # bundle install
rake test       # run the test suite (Minitest)
rake rubocop    # lint
rake            # both
bin/console     # IRB with thaum required
```

To install locally: `bundle exec rake install`. To cut a release: bump `lib/thaum/version.rb`, then `bundle exec rake release`.

## Contributing

Bug reports and pull requests are welcome at https://github.com/urug/thaum.

## License

MIT. See [LICENSE.txt](LICENSE.txt).

### Footnotes

\* Also, a terminal window
