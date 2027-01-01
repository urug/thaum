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

- **App** — top-level container that owns focus and event handling
- **Sigil** — a leaf that draws its own rect and holds nothing else; most take focus, some only show something (stock: `Text`, `TextInput`, `TextArea`, `Select`, `RadioGroup`, `MultiSelect`, `Button`, `ScrollView`, `Table`, `Spinner`, `ProgressBar`, `Checkbox`, `Tabs`, `StatusBar`, `Spacer`, `Rule`, `TreeView`, `LogView`)
- **Octagram** — packages Sigils and other Octagrams into one object, so they can go where one is expected (a Panel's child, a Codex page) or be reused; behavior and chrome are optional (stock: `Panel`, a titled border around one child; `Codex`, named pages shown one at a time)
- **Overlay** — a layer summoned above the App (a dialog, picker or menu) that ends by concluding with a result or being dismissed

An App, an Octagram and an Overlay each have a **layout**: `partition` splits
its rect into regions (`vertical { region(height: 3) { … } }`), and each region
holds a Sigil or an Octagram. See [Layout](docs/layout.md).

## Features

- Buffer-diffing renderer with synchronized output (`\e[?2026h`)
- Truecolor with automatic degradation to 256 / 16 / no-color based on `$COLORTERM` and `$TERM`
- Themes: 48 built in (Catppuccin, Tokyo Night, Rosé Pine, Gruvbox, Nord, …), two of them in the terminal's own colors, and your own, registered by name
- Event dispatch: keys (including non-ASCII UTF-8 input), bracketed paste, mouse (press/release/drag/move/scroll), ticks, resize, suspend/resume
- Key and event mappings: `key_mapping` and `event_mapping` bind keys, chords (`"ctrl+s"`) and event classes to methods; the keys are checked when the class loads, the methods when the app starts
- Hover support: an `on_mouse_leave` hook on every Sigil, called when the pointer moves onto another Sigil or empty space
- Pointer capture: the Sigil that gets a mouse press keeps that press's drag and release events wherever the pointer goes, with coordinates relative to its own rect (`mouse_captured?` says whether it holds one)
- Timers: `after(secs) { … }` and `every(secs) { … }` on any App, Sigil or Octagram, cancelled when the node unmounts and deterministic under test
- Safe output — control characters in drawn content render as visible placeholders (`␛`, `␉`, `␊`), so untrusted text can't inject escape sequences
- Focus with Tab/Shift-Tab and overridable `focus_order`; focus groups (every Panel, by default) are one Tab stop, with the arrow keys moving inside
- Background work via `Thaum::Action` (run on a small built-in thread pool)
- Box-drawing junction merging: adjacent borders resolve to the right corner or tee glyph across light, heavy and double weights, and Panels can share an edge with `join:`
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
back with every cell redrawn. Raw mode turns off the terminal's own signal keys, so
Thaum handles both itself. Neither can be intercepted. Without job control
(no `SIGTSTP`, e.g. Windows) Ctrl-Z is delivered as an ordinary key
(`key: "z", ctrl: true`).

### Guides

- [Examples](docs/examples.md): runnable demos in `examples/`
- [Key and event mappings](docs/mappings.md)
- [Layout](docs/layout.md): regions, sizes, joining Panels
- [Focus](docs/focus.md): Tab, focus groups, arrow keys
- [Reactive attributes](docs/reactive-attributes.md): hover, drags and pointer capture, scrollbars
- [Timers](docs/timers.md)
- [Colors and themes](docs/themes.md): tokens, built-in themes, registering your own
- [Filtering a Select](docs/select-filtering.md)
- [Keeping a Member across partitions](docs/keyed-members.md)
- [Undo in a TextArea](docs/text-area-undo.md)
- [Text fields: placeholder, password and validation](docs/text-fields.md)
- [Copying to the clipboard](docs/clipboard.md)
- [Codex: pages in a region](docs/codex.md)
- [Overlays: dialogs on top](docs/overlays.md)
- [Testing](docs/testing.md)
- [Dev log console](docs/logging.md)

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
