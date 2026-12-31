# Overlays: dialogs on top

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
  def takes_keyboard? = true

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
  `takes_keyboard?` to return true for an overlay that holds no focusable Sigil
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
- **Mouse.** Mouse events start at the top overlay and go down only through
  a backdrop that passes them on. A press on space no region covers goes to
  the overlay's `on_mouse`, where it stops. `backdrop(press:, style:)` with a
  size (`height:` or `width:`, `min:`, `max:`) reserves space the same way `region` does but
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
  `style: :dim` dims every layer below a backdrop (the terminal's faint
  attribute), other overlays included, but never the overlay's own content;
  the default, `style: nil`, leaves them untouched.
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
- **Everything else.** Overlays tick, get each decree in `on_decree` after the
  Sigils and Octagrams in the App's tree, and are laid out again on resize.
  Events an overlay passes on with `emit` bubble to its opener. `summon` called
  from a lifecycle callback or during a repartition waits until the App has
  settled, so it can return before the overlay is open. An overlay whose
  `partition` raises, or whose `focus_order` is invalid, doesn't open: `summon`
  raises the error when it opens the overlay at once, and logs it when the
  summon waited (at startup, it raises). A summon that waited opens nothing,
  with a warning, if what summoned it has left the screen by then, as a Sigil
  summoning from its own `on_unmount` has. Once the app is shutting down, from
  the App's own `on_unmount` on, `summon` opens nothing: it warns and returns
  the overlay without running its block.

`examples/overlay.rb` is a dialog with buttons that asks again on top of
itself.

