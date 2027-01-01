# Focus

One Sigil is focused at a time, in the layer that holds the keyboard. Tab and Shift-Tab move focus, a click
focuses the Sigil it lands on, and `focus(sigil)` on the App moves it from
code. Tab follows the `focus_order` of the App, an Overlay or an Octagram
(an Array of its Sigils; without one, the order they are placed in) and
moves one Octagram at a time, so a `focus_order` keeps each Octagram's
Sigils together. `focus_next` and `focus_prev` walk the same order, one
Sigil at a time.

## Focus groups: Tab between panels, arrows inside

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
  [Including Thaum through your own module](mappings.md#including-thaum-through-your-own-module)).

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

Stock Sigils pass an arrow on when they can't move further, wherever
they sit, so inside a group ↓ on the last item of a RadioGroup moves focus to
whatever is below it:

| Sigil | Passes on |
|---|---|
| `Select`, `RadioGroup`, `MultiSelect`, `Table` | ↑/↓ on the first / last row, or with no rows |
| `TreeView` | ↑/↓ on the first / last visible node; ← on a collapsed top-level node, → on a leaf (otherwise ←/→ collapse, expand and step out or in) |
| `LogView`, `ScrollView` | an arrow when already scrolled to that edge |
| `TextArea` | ↑/↓ on the first / last visual row; ←/→ at the very start / end of the text |
| `TextInput` | ←/→ with the cursor at the start / end |

`Tabs` keeps its wrap. Page Up/Down, Home/End and arrows with Ctrl, Alt or
Shift still stop at the ends. Your own Sigil can do the same by emitting an
arrow it can't use, as `TodoList` does in [What isn't mapped, and falling
through](mappings.md#what-isnt-mapped-and-falling-through). Holding an arrow down past the end of a list carries focus out of
it.

## Telling a cover from a leave in `on_blur`

An Overlay that takes the keyboard blurs the focused Sigil below it and
focuses it again when it ends, so `on_blur` runs both when the user leaves a
field and when a dialog covers it. `in_keyboard_layer?` tells them apart: it
is true while the Sigil's layer (the App, or the open Overlay it is in) holds
the keyboard, and the Overlay holds it before the covered Sigil's `on_blur`
runs. Tab, a click, `focus` from code and the Sigil's own Overlay ending all
blur it with its layer still holding the keyboard. An EmailInput that
validates on blur then leaves `ada@` alone when F1 opens a help Overlay:

```ruby
def on_blur
  return unless in_keyboard_layer?   # covered by an Overlay, not leaving
  validate
end
```

It is false for a Sigil with no App or out of the tree (repartitioned away, or
in an Overlay that ended), and it answers whether or not the Sigil is focused.
Octagrams have it too, with the same meaning (see below).

`on_blur` doesn't run again for a Sigil whose layer ends while it is covered;
put cleanup that must run however it leaves the tree in `on_unmount`. Quitting
unmounts nothing (only the App's `on_unmount` runs), so cleanup at quit
belongs to shutdown.

A `focus` asked for from a covered Sigil's `on_blur`, or a covered Octagram's
`on_focus_leave`, doesn't move the keyboard mid-cover. One into the covered
layer is remembered for that layer and focused when the Overlay ends. One
into the Overlay being opened is focused once the Overlay and its Sigils have
mounted, in place of its `initial_focus`, unless the Overlay's own `on_mount`
(or one of its Sigils') asks for a focus of its own, which replaces it.

## Octagrams hear focus arrive and leave

An Octagram *contains focus* while the focused Sigil is inside it. Override
`on_focus_enter` to act when that starts and `on_focus_leave` when it stops;
neither takes an argument. Nothing runs while focus moves between Sigils
inside it, so a Form that validates on leave needs no check of where focus
went:

```ruby
class AddressForm
  include Thaum::Octagram

  def on_focus_leave
    return unless in_keyboard_layer?   # covered by an Overlay, not leaving
    validate
  end
end
```

Containing focus stops when focus moves out, when an Overlay that takes the
keyboard covers the Octagram's layer, and when the Octagram leaves the tree
while it contains focus: a repartition drops it, its Overlay ends, or its
Codex page is turned away. A cover is the one case where
`in_keyboard_layer?` is false in `on_focus_leave`, as in the covered Sigil's
`on_blur`; when the Overlay ends, `on_focus_enter` runs again with it true.

One focus change runs its hooks in a fixed order:

1. the old Sigil's `on_blur`
2. `on_focus_leave` on each Octagram it is leaving, inner to outer
3. `on_focus_enter` on each Octagram it is entering, outer to inner
4. the new Sigil's `on_focus`

An Octagram that holds both Sigils runs nothing, and `focused_sigil` returns
the new Sigil in every one of them (across a cover, an Overlay ending or a repartition removing
the focused Sigil it is `nil` in `on_blur` and `on_focus_leave`, since the
next Sigil is chosen after). With a Form holding an Address group and
a Phone group, moving from Street to Phone runs Street's `on_blur`, Address's
`on_focus_leave`, Phone's `on_focus_enter` and the phone field's `on_focus`;
the Form hears nothing. A Codex whose page turns runs the left page's
`on_focus_leave` and the shown page's `on_focus_enter`, but not its own.

An Overlay is an Octagram and hears both hooks; the App is not one and
hears neither. A `focus`, `summon`, `conclude`, `dismiss` or `repartition`
asked for from either hook waits until the change in progress has run all
its hooks, as one from `on_blur` does. The exception is a repartition that
removes the focused Sigil: its `on_blur`, and the `on_focus_leave` of each
Octagram removed with it, hold nothing back. A `focus` asked for there runs at
once, and focus repair then leaves focus where it put it. One that is
dropped, or only remembered for a covered layer, leaves the repair to pick. To draw focus
rather than act on it, `Panel#focus_within?` still answers from `render`.
