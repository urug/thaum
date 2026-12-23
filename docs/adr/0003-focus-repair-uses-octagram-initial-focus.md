# 3. Focus repair goes to the innermost surviving Octagram's initial_focus

Date: 2026-12-21
Status: accepted; its repair order extended by [ADR 0010](0010-focus-follows-a-forgotten-keyed-member.md)

## Context
When a repartition removes the focused Sigil, focus has to land somewhere the user didn't choose. Today it goes to the next surviving Sigil in the layer's flat Tab order, wrapping. Because an Octagram's Sigils are contiguous (ADR 0002), removing the last Sigil in a Panel sends focus out of the Panel even when it still holds others: with Panel "Tags" holding `t1 t2 t3` beside a Button `done`, deleting `t3` focuses `done`. App and Overlay already have an overridable `initial_focus`, used at app start and when a layer gets the keyboard back; Octagram has none.

## Options
- **Ask the innermost surviving Octagram for its `initial_focus`, walking outward, and keep the flat successor at the layer root** (chosen). Octagram gains `initial_focus` (no arguments, defaults to its first unit). A Codex's `thaum_claim_focus` still wins first. Costs: deleting from the middle or end of a list jumps to the list's first Sigil unless the Octagram overrides `initial_focus`, and the layer root follows a different rule from Octagrams.
- **Ask `initial_focus` even when every Sigil in the Tab order was rebuilt.** One rule with no exception. Rejected during implementation: every resize of a tree that builds its Sigils in `partition` would send focus back to its Octagram's first Sigil, so a rebuild into the same shape keeps focus in its slot, as it did before.
- **Keep the flat successor everywhere** (today). One rule, already shipped, and it matches where Tab would go next. Lost because focus leaves the Octagram the user is working in whenever the removed Sigil was its last.
- **Next surviving Sigil in the innermost Octagram, else the previous one, built in.** Focus stays next to what was removed, which is what list UIs do, and needs no new hook. Lost because it's position arithmetic used only for removal that apps can't override, where `initial_focus` extends a concept App and Overlay already have.
- **The layer's `initial_focus`, at every level or only at the root.** One rule all the way up, reusing the existing hook. Lost because every flat app regresses: removing `phone` from `name, email, phone, save` would focus `name` instead of `save`, and the App's `initial_focus` is about startup, not repair.
- **Octagram `initial_focus` also governs Tab entry.** One default for every time focus lands in a scope. Lost because Tab entry already has a clear answer (the edge, per the invariant), and Shift-Tab entry has none for a single default. (See ADR 0005 for focus groups, which Tab enters at their remembered Sigil, then `initial_focus`.)

## Decision
After the focused Sigil is removed, focus goes to a Codex's claim if any; else, when every Sigil in the layer's Tab order before the repartition was rebuilt (none of them is still in the tree; a Sigil that wasn't focusable doesn't count) and the new Tab order has the same shape, to the Sigil in the lost one's position, as today; else to the `initial_focus` of the innermost Octagram that enclosed it and is still in the tree, trying each enclosing Octagram outward while it returns nil; else to the next surviving Sigil in the layer's Tab order, as today. An `initial_focus` that returns a Sigil outside its Octagram or one that can't take focus raises `FocusOrderError`, after focus has gone to the next Sigil in Tab order. A covered layer's remembered focus is repaired the same way. Tab entry is unchanged.

## Consequences
- Easier: focus stays in the Octagram the user was working in, and an Octagram can say where it wants focus to go with the same hook App and Overlay use.
- Harder: `focus_successor` needs the removed Sigil's enclosing Octagrams captured before repartition. An Octagram that rebuilds itself in `partition` is a new object and doesn't count as surviving. Two rules depending on the kind of scope need documenting.
- Revisit if: overrides of `initial_focus` mostly reimplement "next, else previous" (then build it in), or if users expect Tab entry to honor `initial_focus` too.
