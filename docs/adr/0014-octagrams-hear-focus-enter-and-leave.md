# 14. Octagrams hear focus enter and leave

Date: 2027-01-01
Status: accepted

## Context
Only a **Sigil** can be focused, so only a Sigil has `on_focus` / `on_blur`. An **Octagram** that needs to act when the user's attention arrives or departs, such as a Form that validates when focus leaves it, can draw it today (`Panel#focus_within?` in `render`) but has no hook to act on it. An Octagram *contains focus* while the focused Sigil is inside it. ADR 0013 made covering a Layer a blur and left open whether covering also ends a group's focus. Overlays are Octagrams and have not been released; the App is not an Octagram (ADR 0011) and gets nothing.

## Options
- **`on_focus_enter` / `on_focus_leave`, run only when containing focus starts or stops** (chosen): `on_focus_enter` runs when the focused Sigil comes inside the Octagram, `on_focus_leave` when it stops being inside: focus moving out, its **Layer** covered by an **Overlay** that takes the keyboard, or the Octagram leaving the tree (a repartition, its Overlay **End**ing, its Codex page turned away) while it contains focus. Nothing runs for moves inside. One change runs the old Sigil's `on_blur`, then `on_focus_leave` inner to outer, then `on_focus_enter` outer to inner, then the new Sigil's `on_focus`. Octagrams that contain both Sigils run nothing, and `focused_sigil` answers the new Sigil throughout a move between Sigils (across a cover or an Overlay ending it is `nil`, as in `on_blur`); an Octagram still waiting for its `on_mount` hears `on_focus_enter` after it. `in_keyboard_layer?` moves up from Sigil, so a leaving hook tells a cover from a real leave with the same guard as ADR 0013. A `focus` asked for from inside any of these hooks waits until the change in progress has run all of them, then runs as a change of its own. It costs up to a hook per enclosing Octagram on every change, and a queue inside `focus`.
- **`on_focus` / `on_blur` on Octagram**: one pair of names for every node, and app authors wouldn't have to learn two. Lost because the names say the Octagram is focused, which the **Focus** entry rules out (at most one focused Sigil), and `focused?` on an Octagram would have to answer something.
- **Run on every focus move inside, like the DOM's `focusin` / `focusout`**: familiar to web developers, and an Octagram hears about each Sigil its children focus. Lost because every Octagram up the tree would run on a move between two of its own children, so a Form that validates on leave would have to check whether focus really left: the state change apps want would be left for them to work out.
- **No hooks; read `focus_within?` in `render`**: no new API, and Panel already works this way. Lost because `render` draws and must not act, so side effects on leave (validate, commit, close a menu) have nowhere to run.
- **Leaving hooks skip covers**: a Form behind a help Overlay keeps its state untouched without a guard. Lost because the Form would contain focus while nothing in its Layer is focused, contradicting the Focus entry and the Sigil rule in ADR 0013; the moved `in_keyboard_layer?` gives the same result with one line.
- **A `focus` from inside a hook runs at once and stops the outer change**: fewer hook calls, and the last request still wins. Lost because every hook would have to allow for the change being cut short partway, and a Sigil could get `on_blur` with no `on_focus` before it (today's behavior, which already breaks the alternation).

## Consequences
- Easier: group-level reactions to focus without diffing in `render`; every focus change runs the same fixed order of hooks, each hook once.
- Harder: `FocusHandoff#focus` has to queue a nested `focus`, and Overlay roots, Codex and Panel all get hooks they must not break by overriding; the order has to hold across cover, release and removal.
- Revisit if: apps need to know where focus went in `on_focus_leave` (the hooks take no arguments), or the per-change hook count shows up in profiles on deep trees.
