# Glossary

## Action
A unit of background work: a class that includes `Thaum::Action`, whose public methods, called on the class, run on the thread pool and report back by emitting **Event**s. An Action's Events always go to the App's `event_mapping` / `on_event`, never to whatever started it, since that may have left the tree by the time the work finishes.
_Code:_ `Thaum::Action`, `Action#emit`
_Avoid:_ job (Rails' word; an Action has no queue backend, retries or persistence), task, and action for a **Mapped method**

## Anchor
The Sigil or Octagram an Overlay's `partition` placed content next to with `below`, `above` or `beside`. The Overlay is laid out again when its anchor moves and is **Dismiss**ed when its anchor leaves the tree; a `Rect` given in its place is a position, not an anchor.
_Code:_ the first argument of `Overlay#below` / `#above` / `#beside`; `Overlay#thaum_anchor_nodes`, `#thaum_anchor_gone?`, `#thaum_anchor_moved?`
_Avoid:_ target (TreeView and focus use it), parent (a layout-tree word; an anchor is in another layer's tree)

## App
The program's root and the bottom **Layer**: it is handed the whole screen and lays it out with its **Partition**, and it owns what is app-wide: the **Decree**, quitting, the clipboard, and the **Event**s every **Action** **Emit**s. Unlike an **Overlay** it is not an **Octagram**; it is never placed, summoned or reused, and `Thaum.run` runs one.
_Code:_ `Thaum::App`, `lib/thaum/app.rb`, `App.run`, `Thaum.run`
_Avoid:_ application (Rails' word, and the user's word for the whole program), window, screen (the terminal itself)

## Backdrop
Space an **Overlay**'s **Partition** reserves with `backdrop` that holds nothing, so the **Layer** below shows through, and whose `press:` says what a mouse event there does: `:block` eats it, `:dismiss` eats it and, on a press, **Dismiss**es the Overlay first, `:pass` sends it to the Layer below, and `:dismiss_and_pass` sends it on too, after dismissing the Overlay on a press; `style: :dim` dims what the Layers below show within it. A cell no region covers (an inset, a gap) is part of the Overlay, not a backdrop.
_Code:_ `Overlay#backdrop(press:, style:, **size)`, the backdrops `#centered`, `#below`, `#above` and `#beside` add around their block, `Overlay#thaum_backdrop_press_at`, `Runtime::Dispatch::PASSING`, `Dispatch.backdrop_press` / `.on_backdrop`
_Avoid:_ background (an Octagram's `render` background is drawn content; a backdrop draws nothing), empty space or gap (a cell no region covers is the Overlay's own and eats the press)

## Capture
The hold a mouse `:press` gives the Sigil it hit, or the **Layer**'s root when it hit none, on every `:drag` and the `:release` that follow: they go to that captor wherever the pointer is, with coordinates relative to its rect. An **Overlay** opening, or the captor **Unmount**ing (its own Overlay **End**ing included), cancels it and the rest of the gesture goes to no one, while an Overlay ending elsewhere leaves it held; a release that went missing (a `:move`, a second `:press`, a chord) cancels it, and that event and the ones after it go by position (a `:press` starting a new capture). A `:scroll` still goes to whatever is under the pointer.
_Code:_ `Sigil#mouse_captured?`, `App#thaum_mouse_capture`, `Runtime::Dispatch.capture_press` / `.route_captured` / `.cancel_capture`, `Dispatch::SWALLOW` (a capture cancelled mid-gesture), `Dispatch::LOST_RELEASE`
_Avoid:_ gesture as a term (prose for a press through its release; the capture is what the framework holds), drag (`:drag` is one event action, and a capture can end with no drag)

## Codex
A stock **Octagram** that holds named **Page**s in a fixed order and shows one at a time. Moving between them is turning (`turn_to`, `turn_next`, `back`), and a Page asks for a turn by emitting a request event.
_Code:_ `Thaum::Codex`, `lib/thaum/codex.rb`, `#turn_to`, `#turn_next`, `#back`, `#history`, `Codex::TurnedEvent`
_Avoid:_ router, tabs (`Tabs` is a stock Sigil; a Codex draws no tab strip), stack (Pages have a fixed order; only `history` is stacked)

## Conclude
To end an Overlay with a value, which the `on.conclude` block given to `summon` receives. Only the Overlay itself concludes; the other way an Overlay ends is to **Dismiss**.
_Code:_ `Overlay#conclude`, `OverlayOutcomes#conclude`
_Avoid:_ submit, confirm (one dialog's meaning; a concluded value can be anything, `false` included), return (an Overlay is summoned, not called)

## Decree
The single, deep-frozen Hash the App issues to say how things stand app-wide. Each new decree wholly replaces the last (nothing is merged) and is delivered to every mounted Sigil, Octagram and Overlay, bottom **Layer** first; the App itself never receives one. A node that **Mount**s later gets the current decree right after its `on_mount`; before the App's first decree there is none. A node may not **Emit** from `on_decree`; one mounted while a decree is being delivered may emit from its `on_mount`, and the Event waits until the delivery ends. One key is Thaum's, `:thaum`: a Hash of the framework's own settings, today only `:theme` (a registered name or a `Theme`); every other key, a bare `:theme` included, is the App's. A decree that names no theme means `Themes::DEFAULT`, since nothing carries over from the last.
_Code:_ `App#decree` (private), `#on_decree`, `Concerns::Decree`, `Thaum::EmitFromDecreeError`, `App#theme`, `Thaum::ThemeOverrideError`, `Concerns::DecreeInternals::THAUM_KEYS` (internal; today `[:theme]`)
_Avoid:_ context (reads as subtree- or call-scoped, as in React or Go), state (a node's own state is something else), snapshot (Tree.snapshot and test snapshots), broadcast (momentary; a late-mounting node still gets the current decree)

## Dismiss
To end an Overlay without a value, whoever ends it: the user (plain Escape, a `press: :dismiss` or `:dismiss_and_pass` backdrop), the Overlay itself, its **Opener** or other code holding it, the ending of the Overlay it was summoned from, or its Opener or **Anchor** leaving the tree. The `on.dismiss` block given to `summon` can't tell which.
_Code:_ `Overlay#dismiss`, `OverlayOutcomes#dismiss`; framework-ended in `OverlayStack#thaum_remove_overlay` (cascade) and `#thaum_repartitions_settled` (left behind)
_Avoid:_ cancel (implies the user chose it; a dismiss may be the framework's), close (says nothing about the outcome)

## Emit
To send an **Event**, a key or other input one step toward the App: from a Sigil or Octagram to its enclosing Octagram (or the App), from an Overlay to its **Opener**, and from an Action straight to the App through the main queue. It both originates a new Event and passes on one the class was given, skipping the class's own `on_key` / `on_event`; repeated hop by hop, it is what makes input bubble.
_Code:_ `Sigil#emit`, `Octagram#emit`, `Action#emit`; received by `#thaum_dispatch_from_child`
_Avoid:_ propagate (code comments' word for the same hop), dispatch (`Runtime::Dispatch` routes from the queue, not one hop), pass on as a method name (it's prose for emitting what you were given)

## End
What an Overlay does when it stops being open: it either **Conclude**s or is **Dismiss**ed, and the matching outcome block given to `summon` runs, if one was given. An Overlay is open from when `summon` puts it on the stack (which can be after `summon` returns, when the App is busy) until it ends.
_Code:_ `OverlayStack#thaum_end_overlay(overlay, kind, value)`, `#thaum_overlay_open?`
_Avoid:_ close (says nothing about the outcome), open as a verb (an Overlay is summoned; open is its state)

## Event
Something emitted to say what happened, by a Sigil, Octagram or Overlay (bubbling from there) or by an Action (straight to the App): `Button::PressedEvent`, `TextInput::SubmittedEvent`, or an app's own made with `Event.define`. It is handled by `event_mapping` or `on_event`. Keys, mouse input, pastes, ticks and resizes also include `Thaum::Event` but are called by their own names (`KeyEvent`, `MouseEvent`, `PasteEvent`, `TickEvent`, `ResizeEvent`) and never reach `event_mapping`.
_Code:_ `Thaum::Event`, `Event.define`, `#emit`, `event_mapping`, `#on_event`

## Focus
Being the one **Sigil** in the App that keys go to first. At most one Sigil is focused at a time, and it is always in the **Keyboard layer**; a Layer an **Overlay** covers has no focused Sigil, only the one it remembers, which is focused ahead of the Layer's `initial_focus` when that Layer is the Keyboard layer once more, if it can still take focus. An **Octagram** contains focus while the focused Sigil is inside it.
_Code:_ `App#focus`, `App#focused_sigil`, `#on_focus` / `#on_blur`, `Sigil#focusable?`, `thaum_layer_focus` (the remembered Sigil per Layer), `Octagram#on_focus_enter` / `#on_focus_leave`, `Panel#focus_within?`
_Avoid:_ has the keyboard for a Sigil (a Layer holds the keyboard), active (`Tabs#active` is a Sigil's own chosen tab), selected (a list's chosen row, which a Sigil keeps whether or not it is focused), focused for an Octagram (it contains focus; only a Sigil is focused)

## Focus group
An **Octagram** that is one stop in Tab's cycle and inside which the arrow keys move focus, following its **Partition**. It remembers the Sigil last focused inside it, where Tab enters it next. A Panel is one unless built with `focus_group: false`; only a leaf focus group, one with no focus group inside it, is a stop, and one holding others is walked like any **Focus scope**.
_Code:_ `focus_group` (class macro), `Octagram#focus_group?`, `Panel.new(focus_group:)`, `Octagram#move_focus`
_Avoid:_ panel for the concept (Panel is one class that is a focus group by default and can opt out), pane (the scrollbar example's word for a Panel), tab stop (a Sigil outside every group is one too)

## Focus scope
A region of Tab's cycle: the root of the **Keyboard layer**, or any Octagram. Tab steps through a focus scope's units, each a focusable Sigil or a nested Octagram counted as one unit; at an Octagram's boundary it leaves for the enclosing scope, and only the layer's root wraps around. A leaf **Focus group** is a unit Tab doesn't step inside unless it is the layer's only stop.
_Code:_ `Concerns::TabNavigation`, `Concerns::FocusTree`, `#thaum_focus_scope_units`
_Avoid:_ scope on its own (too generic; a `key_mapping` "fires" somewhere, it has no scope)

## Frame
One whole-screen draw, covering every **Sigil** and **Octagram** with a rect, each **Layer**'s tree in turn from the bottom. A frame is painted: its nodes render into a buffer, which is then presented. The buffer starts empty; presenting compares it with the last frame's and writes what changed to the terminal.
_Code:_ `Runtime::Painter.paint`, `Rendering::Renderer#present`, `Runtime::Loop#paint_if_dirty`, `#request_redraw` and `redraws_on` (which ask for one), `Test::Harness#frames`
_Avoid:_ render for the whole screen (a node renders only its own rect), repaint or redraw as a noun (the first frame redraws nothing), frame for the surface a node draws on (that is its `Canvas`; ratatui uses Frame that way)

## Keyboard layer
The **Layer** that holds the keyboard: the topmost **Overlay** that took it when it opened, or else the **App**. Keys go to its focused Sigil, or to its root when nothing is focused; an Overlay that opened without taking the keyboard (`takes_keyboard?` false, such as an autocomplete list) can be open above it, and the Toaster, which is never asked, always is.
_Code:_ `thaum_keyboard_root`, `thaum_focus_layers`, `Overlay#takes_keyboard?`, `#in_keyboard_layer?` (`Concerns::LayerMember`, on Sigils and Octagrams)
_Avoid:_ top layer (an Overlay above it may not hold the keyboard), keyboard root in docs (internal name; root is an internal word, as in **Layer**), `focusable?` on an Overlay (its pre-release name; it meant "takes the keyboard", never "can be focused")

## Keyed member
A **Member** that a Layout node builds once under a key it chooses and gets back as the same object on every **Partition**, so a pass that places it again keeps it **Mount**ed, with its state, focus and timers, instead of replacing it. Keys belong to the node that holds them; a pass that leaves a key out **Unmount**s its Member, but the node keeps the object, and the object's own state, until it forgets the key.
_Code:_ `Concerns::KeyedMembers#member(key) { ... }`, `#forget(key)`, `@thaum_members`
_Avoid:_ keyed sigil (it can be an Octagram), cached (a cache may drop or rebuild an entry on its own; a keyed member stays until it's forgotten)

## Layer
A root drawn over the whole screen, stacked: the App is the bottom layer, and each open Overlay is a layer above it, the latest on top (the framework's Toaster, an Overlay opened at startup rather than summoned, sits on top for good, is one too). Wherever a layer places nothing, the layer below shows through.
_Code:_ App, `Thaum::Overlay`, `OverlayStack`, `Concerns::LayerRoot`
_Avoid:_ root in docs (internal word, also used for the root of any tree walk), screen (the terminal itself)

## Layout
The ability to partition a rect into regions (`partition`, `vertical`, `horizontal`, `region`), and the mixin that grants it. App, Overlay and Octagram have a layout; Layout is not an entity of its own.
_Code:_ `Thaum::Layout`, `lib/thaum/layout.rb`
_Avoid:_ "a Layout" as a noun for a node, plain or bare Layout (a class with only a layout is an Octagram that hasn't said so), Arrangement

## Mapped method
The instance method a `key_mapping` or `event_mapping` entry names with a Symbol, called when that key or **Event** reaches the class; it takes the event or nothing. Input that no entry maps goes to `on_key` or `on_event` instead.
_Code:_ the values of `key_mapping` and `event_mapping`; called by `Concerns::Delivery#thaum_deliver_key` and `#thaum_deliver_event`
_Avoid:_ action (means a `Thaum::Action`, work run on the background thread pool), handler (the `on_key` / `on_event` hooks a mapping falls through to)

## Member
Anything a Layout's region can hold: a **Sigil**, or an **Octagram** other than an **Overlay**. The **App** and every Overlay are never Members; each is the root of its own **Layer**.
_Code:_ no constant; the value a `region` block returns (`Layout#place_child`)
_Avoid:_ node in docs (internal word for anything in a tree, roots included; TreeView also uses it for tree items), component (implies a distributable unit), child (only means something relative to a parent), Theme member (say token)

## Mount
To enter the tree of the App or an open Overlay as a Sigil or **Octagram**: `on_mount` runs and the node is wired to the App, so it can **Emit**, `summon` and run timers. A node mounts each time it enters after being out (a partition placing it, its Overlay opening, its Codex page turned into view). It doesn't mount again when it stays in the tree, even if a repartition moves it to another Octagram.
_Code:_ `Lifecycle.mount`, `App#thaum_mount_node`, `#on_mount`, `thaum_mounted` (`nil` until the first mount)
_Avoid:_ attach (internal half of mounting: the wiring to the App), show (a node can be mounted and covered by an Overlay)

## Octagram
An object with an identity that packages **Member**s, so they can be given where one Member is expected (a Panel's child, a Codex **Page**) or reused; it is placed in a region as a Member itself, or, as an **Overlay**, layered over the App. It may add behavior or chrome (handlers, a `render` background, a `partition_inset`, timers, `summon`, lifecycle hooks), but grouping alone is enough.
_Code:_ `Thaum::Octagram`, `lib/thaum/octagram.rb`; stock: `Thaum::Panel`, `Thaum::Codex`
_Avoid:_ component (implies a distributable unit; reuse is not what makes an Octagram), composite

## Opener
What an Overlay was summoned from: the App, or a Sigil or **Octagram** (an Overlay included) whose `summon` opened it. Events the Overlay passes on with `emit` go to its opener and then up the opener's own chain; an Overlay is the root of its own **Layer** and has no tree parent.
_Code:_ the `opener:` argument of `OverlayStack#thaum_summon`, `thaum_overlay_openers`; held as the Overlay's `thaum_handler_parent`
_Avoid:_ parent (a layout-tree word), summoner (`Concerns::Summoner` is the mixin that grants `summon`, not the role)

## Overlay
An **Octagram** that is its own **Layer** over the App rather than a **Member** placed in a region: it is handed the whole screen, and wherever its **Partition** places nothing the layer below shows through. It is opened by being summoned from an **Opener** and **End**s by one **Conclude** or **Dismiss**; the Toaster is one opened at startup instead.
_Code:_ `Thaum::Overlay`, `lib/thaum/overlay.rb`, `#summon`; stock: `Thaum::Toaster`
_Avoid:_ dialog (one kind of Overlay; the Toaster is one too), modal (it may pass presses through its backdrop), popup, window

## Page
A **Member** a **Codex** shows under a name, one at a time: any Sigil or Octagram as it is, another Codex included. Each is built on its first visit and kept for the Codex's lifetime; it knows it is a Page only if it includes `Codex::Navigation` to ask for turns.
_Code:_ `Codex.pages` / `Codex.page`, `#current_page`, `#current_page_name`, `Codex::Navigation`
_Avoid:_ screen (the terminal itself), tab (`Tabs` is a stock Sigil)

## Partition
To divide a rect into non-overlapping regions, and the hook an entity with a layout overrides to do it. Regions never overlap, but gaps, padding and alignment can leave cells that belong to no region.
_Code:_ `#partition`, `#repartition`, `thaum_run_partition`

## Sigil
A **Member** that draws its own rect and holds no other Members: the leaf of a layout tree, and the only thing that can take focus. Most take focus; some only show something (`Text`, `Spacer`, `Rule`, `ProgressBar`) and say so with `focusable? = false`.
_Code:_ `Thaum::Sigil`, `lib/thaum/sigil.rb`; stock: `lib/thaum/sigils/`
_Avoid:_ component (implies a distributable unit), control (implies it takes input; Text doesn't), widget (GUI-generic; for the ones in `lib/thaum/sigils/` say stock Sigil)

## Tick
One step of the app's clock, delivered as a `TickEvent` carrying the seconds since the last tick to every mounted **Sigil** and **Octagram** and to every **Layer**'s root, the **App** first, then each **Overlay**; each node's timers advance before its `on_tick` runs.
_Code:_ `Thaum::TickEvent` (`time`, `delta`), `#on_tick`, `Runtime::TickClock`, `Runtime::Dispatch.route_tick`, `Thaum.run(tick:)` (the interval, 0.1s by default), `Test::Harness#tick`
_Avoid:_ frame (a tick draws nothing; game loops use the two words interchangeably)

## Timer
A block an **App**, **Sigil** or **Octagram** has scheduled to run once (`after`) or repeatedly (`every`) after a number of seconds, counted down by **Tick**s rather than the wall clock. It belongs to the node `after` or `every` was called on, not to the code that called it.
_Code:_ `Thaum::Timer` (`cancel`, `cancelled?`, `repeating?`), `Concerns::Scheduling#after` / `#every`, `Thaum::Scheduler`
_Avoid:_ scheduler (the per-node holder of a node's timers, not one timer)

## Token
One of a Theme's named, purpose-based colors (`fg`, `bar_bg`, `error_fg`, …), and the Symbol that names it (`:bar_bg`). A Sigil color option takes a token or a raw color; a token is looked up at render time in the theme the current **Decree** names (`Themes::DEFAULT` before the first decree or when it names none).
_Code:_ `Thaum::Theme`, `Theme.tokens`, `Theme.token?`, `Theme#resolve`
_Avoid:_ member (now means what a region holds; `Theme.members` is Ruby's `Data` API), color (can't tell the name from the value)

## Unmount
To leave the tree of the App or an open Overlay: `on_unmount` runs, the node's timers are cancelled, and it is cut off from the App. After that its **Emit**s are dropped and `summon` opens nothing. A partition that no longer returns it, its Overlay **End**ing, or its Codex page being turned away unmounts it. The object can **Mount** again later.
_Code:_ `Lifecycle.unmount` and `Lifecycle.detach` (always called together), `#on_unmount`, `thaum_mounted == false`
_Avoid:_ detach (internal name for cutting the node off; it is never a separate state), remove (says what happened to the tree, not the node), hide (a page out of sight is unmounted, not hidden)
