# Reactive attributes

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

`Text#content`, `TextInput#placeholder`, `ProgressBar#value`, `Spinner#frame` and `StatusBar#segments` are declared this way.

## Hover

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

## Drags and pointer capture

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

## Scrollbars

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
`@bar.on_mouse(event, extent:) { |offset| ... }`, which returns true when the bar
took the event. `Thaum::Scrollbar::Extent.new(offset:, content:, viewport:)`
is all it needs to know: the first row shown, how many rows there are, and how
many fit.

