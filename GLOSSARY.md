# Glossary

## Focus scope
A region of Tab's cycle: the root of the layer holding the keyboard (the App or an Overlay), or any Octagram. Tab steps through a focus scope's units, each a focusable Sigil or a nested Octagram counted as one unit; at an Octagram's boundary it leaves for the enclosing scope, and only the layer's root wraps around.
_Code:_ `Concerns::TabNavigation`, `Concerns::FocusTree`, `#thaum_focus_scope_units`
_Avoid:_ scope on its own (the README uses it for where a `key_mapping` applies)

## Layer
A root drawn over the whole screen, stacked: the App is the bottom layer, and each open Overlay is a layer above it, the latest on top (the framework's Toaster, an always-on-top Overlay, is one too). Wherever a layer places nothing, the layer below shows through.
_Code:_ App, `Thaum::Overlay`, `OverlayStack`
_Avoid:_ root in docs (internal word, also used for the root of any tree walk), screen (the terminal itself)

## Layout
The ability to partition a rect into regions (`partition`, `vertical`, `horizontal`, `region`), and the mixin that grants it. App, Overlay and Octagram have a layout; Layout is not an entity of its own.
_Code:_ `Thaum::Layout`, `lib/thaum/layout.rb`
_Avoid:_ "a Layout" as a noun for a node, plain or bare Layout (a class with only a layout is an Octagram that hasn't said so), Arrangement

## Member
Anything a Layout's region can hold: a Sigil or an Octagram. App and Overlay are never members; each is the root of its own tree.
_Code:_ no constant; the value a `region` block returns (`Layout#place_child`)
_Avoid:_ node in docs (internal word for anything in a tree, roots included; TreeView also uses it for tree items), component (implies a distributable unit), child (only means something relative to a parent), occupant (earlier name), Theme member (say token)

## Octagram
A Member that packages other Members into one object with an identity, so it can be given where one Member is expected (a Panel's child, a Codex page) or reused. It may add behavior or chrome (handlers, a `render` background, a `partition_inset`, timers, `summon`, lifecycle hooks), but grouping alone is enough.
_Code:_ `Thaum::Octagram`, `lib/thaum/octagram.rb`; stock: `Thaum::Panel`, `Thaum::Codex`
_Avoid:_ component (implies a distributable unit; reuse is not what makes an Octagram), composite

## Partition
To divide a rect into non-overlapping regions, and the hook an entity with a layout overrides to do it. Regions never overlap, but gaps, padding and alignment can leave cells that belong to no region.
_Code:_ `#partition`, `#repartition`, `thaum_run_partition`

## Token
One of a Theme's named, purpose-based colors (`fg`, `bar_bg`, `error_fg`, …), and the Symbol that names it (`:bar_bg`). A Sigil color option takes a token or a raw color; a token is looked up in the current theme at render time.
_Code:_ `Thaum::Theme`, `Theme.tokens`, `Theme.token?`, `Theme#resolve`
_Avoid:_ member (now means what a region holds; `Theme.members` is Ruby's `Data` API), color (can't tell the name from the value)
