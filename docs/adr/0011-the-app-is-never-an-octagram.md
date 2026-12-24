# 11. The App is never an Octagram

Date: 2026-12-24
Status: accepted

## Context
An Overlay is an Octagram (`module Overlay; include Octagram`) that is its own Layer; the App includes Layout and its own concerns but not Octagram. That asymmetry looks like an oversight, and including Octagram in App looks like a cleanup: one surface for handlers and lifecycle across both layer roots, and a `render` hook on the App for free (today the Painter paints a root only if it is an Octagram, `Tree.draw_walk`, so an App-wide background means wrapping the tree in a root Octagram; `partition_inset` already works on an App, through `Layout#thaum_inset_for_partition`).

## Options
- **The App is not an Octagram; App and Overlay share only what a Layer root needs** (chosen): `Concerns::LayerRoot` holds what they genuinely duplicated (`thaum_root = self`, the first-focusable `initial_focus`, Tab interception before dispatch), included by App and by Overlay after Octagram so its methods win over Octagram's. It costs the App a `render` hook until one is added to it directly, and keeps `handler_name_for` written twice (App and Octagram).
- **App includes Octagram, as Overlay does**: one model for every node with a layout and handlers, and `render` works on the App at once. It lost because Octagram's contract assumes a node that enters and leaves a tree, receives decrees and sits under a handler parent; the App does none of these (its `on_mount` and `on_unmount` run once per run, at start-up and shutdown, not as it joins or leaves a tree). Included last, Octagram's `summon`, `move_focus` and `initial_focus` replace the App's: `summon` and `move_focus` read a nil `thaum_app` and do nothing, and `initial_focus` follows `focus_order` instead of taking the first focusable Sigil, so start-up focus moves. Included first, those survive only by include order, and the App gains hooks that never fire (`emit` drops silently where it raised `NoMethodError`; `on_decree` is never delivered, by ADR 0007). That is the defined-but-ignored hook ADR 0001 removed. It would also let App classes declare `focus_group` (`Mappings#focus_group` refuses only non-Octagrams and Overlays), and `test/test_internal_method_names.rb` would catch none of it; only `test/test_layer_root.rb`, which pins that the App is not an Octagram and that `LayerRoot`'s methods win on App and Overlay, would fail.

## Consequences
- Easier: the App stays the fixed point. ADR 0003's repair, ADR 0005's focus groups and ADR 0007's one-way decree need no App exception.
- Harder: an App-wide `render` needs its own hook on App.
- Revisit if: the App can enter and leave a tree or gains a handler parent, for example Apps nested inside a host.
