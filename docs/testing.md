# Testing

## End-to-end: `Thaum::Test::Harness`

`require "thaum/test"` gives you a headless harness that drives your app
through the real run loop with no TTY and no background threads (a fake
terminal, a synchronous event queue, and `Action`s run inline). As in production,
an `Action` that raises is reported (to stderr, or the log when one is active)
and not raised into the handler that called it. Push input, then assert on the
rendered screen and the app's state:

<!-- doc-test: testing-harness -->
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
`suspensions` (how many suspends, such as a Ctrl-Z press, were simulated; each
resumes at once, so the test process is never stopped). Timers
(`after`/`every`) advance only on `tick`, so they're deterministic under test. When the
block exits, the harness closes: as `Thaum.run` does when it returns, it runs the
App's `on_unmount` once (whether or not the app quit), then restores the global
`Thaum::Action` queue and pool. So assert on what `on_unmount` did after
`Harness.run` returns. If you use `Harness.new` instead, call `close` yourself.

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
`steps` returns every input as an Array, and `failure_report` the report text, if
you drive a `Harness.new` yourself.

## Unit-level: snapshots

To test a single Sigil's rendering in isolation, render it into a `Buffer` and
snapshot it:

<!-- doc-test: testing-snapshot -->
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

`actual:` is a String. Use `buffer.to_text_snapshot` for plain text or `buffer.to_ansi_snapshot` to include colors and styles. The first run writes `test/snapshots/my_sigil/greeting.txt` (`.ans` if the string contains ANSI escapes) and passes with a warning; a project with `spec/snapshots` and no `test/snapshots` gets it there instead. Re-run with `UPDATE_SNAPSHOTS=1` to refresh existing snapshots. To snapshot a whole screen mid-test, pass `harness.text`.

`require "thaum/minitest"` mixes `assert_snapshot` into every `Minitest::Test`. To add it to another class, `include Thaum::Test::SnapshotMatcher`.

