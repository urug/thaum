```
╭─────────────────────────────────────────────────────╮
│  ▒▒▒▒▒▒▒▒╗ ▒▒╗  ▒▒╗  ▒▒▒▒▒╗  ▒▒╗   ▒▒╗ ▒▒▒╗   ▒▒▒╗  │ 
│  ╚══▒▒╔══╝ ▒▒║  ▒▒║ ▒▒╔══▒▒╗ ▒▒║   ▒▒║ ▒▒▒▒╗ ▒▒▒▒║  │
│     ▒▒║    ▒▒▒▒▒▒▒║ ▒▒▒▒▒▒▒║ ▒▒║   ▒▒║ ▒▒╔▒▒▒▒╔▒▒║  │
│     ▒▒║    ▒▒╔══▒▒║ ▒▒╔══▒▒║ ▒▒║   ▒▒║ ▒▒║╚▒▒╔╝▒▒║  │
│     ▒▒║    ▒▒║  ▒▒║ ▒▒║  ▒▒║ ╚▒▒▒▒▒▒╔╝ ▒▒║ ╚═╝ ▒▒║  │
│     ╚═╝    ╚═╝  ╚═╝ ╚═╝  ╚═╝  ╚═════╝  ╚═╝     ╚═╝  │ 
╰─────────────────────────────────────────────────────╯
```
> A Thaum is the basic unit of magical strength. It has been universally established as the amount of magic needed to create one small white pigeon or three normal-sized billiard balls. [*](#Footnotes)
>
> — Terry Pratchett

Compose full-screen TUI apps from a few parts:

- **App** — top-level container that owns layout, focus, and event handling
- **Layout** — vertical/horizontal split DSL (`region(height: 3)`, `region(width: :fill)`, …)
- **Sigil** — focusable, renderable leaf component (`Text`, `TextInput`, `Select`, `Button`, `ScrollView`, `Table`, `Spinner`, `ProgressBar`, `Checkbox`, `Tabs`, `StatusBar`)
- **Octagram** — composite that contains sigils and presents itself as a distributable component

Features:

- Buffer-diffing renderer with synchronized output (`\e[?2026h`)
- Truecolor with automatic degradation to 256 / 16 / no-color based on `$COLORTERM` and `$TERM`
- Themes (8 built-in palettes — Solarized, Gruvbox, Catppuccin, …)
- Event dispatch: keys (including non-ASCII UTF-8 input), bracketed paste, mouse (press/release/drag/move/scroll), ticks, resize, suspend/resume
- Hover support: an `on_mouse_leave` hook on every Sigil, called when the pointer moves onto another Sigil or empty space
- Timers — `after(secs) { … }` / `every(secs) { … }` on any App, Sigil, or Octagram, cancelable and deterministic under test. A node's timers are cancelled when it unmounts, so schedule recurring ones in `on_mount`
- Safe output — control characters in drawn content render as visible placeholders (`␛`, `␉`, `␊`), so untrusted text can't inject escape sequences
- Focus with Tab/Shift-Tab cycling and overridable `focus_order`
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
  def partition
    vertical do
      region(height: :fill) { Thaum::Text.new(content: "Hello World!", align: :center) }
    end
  end

  def on_key(event)
    quit if event.key == :escape
  end
end
```

For a longer-lived app, define a class and start it with `.run`. `include
Thaum::App` adds a `.run` class method:

```ruby
require "thaum"

class HelloWorldApp
  include Thaum::App

  def on_key(event)
    quit if event.key == :escape
  end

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
bundle exec ruby examples/picker.rb          # filter-as-you-type list selector
bundle exec ruby examples/todo.rb            # TextInput + custom list + button
bundle exec ruby examples/stopwatch.rb       # on_tick driven
bundle exec ruby examples/scheduler.rb       # after / every timers
bundle exec ruby examples/mouse.rb           # click and scroll-wheel handling
bundle exec ruby examples/button_mouse.rb    # Button hover / pressed states
bundle exec ruby examples/modal.rb           # modal overlay, Escape-dismissable
bundle exec ruby examples/theme_picker.rb    # cycle the built-in themes
bundle exec ruby examples/layout_demo.rb     # nested Layout DSL + border junctions
bundle exec ruby examples/octagram_picker.rb # picker packaged as an Octagram
```

Per-sigil demos: `text.rb`, `text_input.rb`, `select.rb`, `checkbox.rb`, `tabs.rb`, `spinner.rb`, `progress_bar.rb`, `scroll_view.rb`, `table.rb`, `status_bar.rb` (`Button` is covered by `button_mouse.rb`).

The `Thaum.log` dev log console (`examples/log_reader.rb` + `examples/log_generator.rb`) is documented in [docs/logging.md](docs/logging.md).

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

  attr_reader :count

  def initialize
    @count = 0
    @label = Thaum::Text.new(content: "0")
  end

  def partition
    vertical { region(height: :fill) { @label } }
  end

  def on_key(event)
    case event.key
    when "+"     then @label.content = (@count += 1).to_s
    when :escape then quit
    end
  end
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
`frames` (the number of paints so far), `focused`, `app`, `running?` and
`suspensions` (suspends such as a Ctrl-Z press, simulated as an immediate
resume, so the test process is never stopped). Timers
(`after`/`every`) advance only on `tick`, so they're deterministic under test. The
block form restores the global `Thaum::Action` queue and pool when it exits. If
you use `Harness.new` instead, call `close` yourself.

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
