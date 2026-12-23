# 10. Focus follows a forgotten Sigil's key to the Sigil rebuilt under it

Date: 2026-12-23
Status: accepted; not yet implemented

## Context
`docs/keyed-members.md` gives `forget(key)` then `repartition` as the way to reset a form: the old **Keyed member** unmounts and the node builds a fresh one under the same key. When the forgotten Sigil held focus, focus repair (ADR 0003) treats the fresh one as unrelated. Only part of the Tab order was rebuilt, so the same-slot rule doesn't apply, and focus goes to the enclosing Octagram's `initial_focus`, else the next Sigil. With an App holding keyed `:name` and `:email` TextInputs, clearing `:name` while typing in it moves the cursor to `:email`. An app can't put it back cleanly: `focus` refuses a Sigil that isn't mounted, so it can only refocus after the repartition, and by then `:email` has had `on_focus` and `on_blur` run.

## Options
- **Prefer the Sigil rebuilt under the forgotten key** (chosen). When the focused Sigil was forgotten by its node and the same node builds a focusable Sigil under the same key in the same repartition, focus goes there. It ranks after a Codex's claim and before the same-slot rule and `initial_focus`. A key that isn't rebuilt (a deleted record's `[:row, id]`) falls through to the existing rules unchanged. Costs: `forget` must remember key → old instance until the next repartition, which couples `KeyedMembers` to `FocusHandoff`, and repair gains a rule that depends on how a Sigil was built.
- **Keep ADR 0003's order; apps refocus explicitly** (`forget(:name); repartition; focus(member(:name))`). No new rule and no coupling, and the focus move is written where it happens. Lost because the detour runs `on_focus` then `on_blur` on a Sigil the user never chose (an `:email` that validates on blur flashes an error), and because the documented reset idiom would leave the cursor somewhere else unless every app remembers the extra line.
- **Also follow a forgotten keyed Octagram** to the new Octagram's entry (`initial_focus`, else its first unit). Same reasoning for a reset Panel. Deferred: unlike a Sigil, the new Octagram has no single counterpart for the focused Sigil, and no app needs it yet.

## Decision
In `FocusHandoff#repair_target`, after `claimed_focus` and before `rebuilt_slot`: if the lost Sigil was forgotten by the node that keyed it since the last repartition, and that node now holds a focusable, mounted Sigil under the same key, focus goes to it. Only Sigils; a forgotten keyed Octagram keeps ADR 0003's rules. The rest of ADR 0003's order stands.

## Consequences
- Easier: forget + repartition resets a field without taking the user out of it, and no unrelated Sigil gets focus hooks.
- Harder: repair must know which keys were forgotten during the pass and by whom, and the rule disappears if the app resets by building a new object without a key.
- Revisit if: keyed Octagrams are reset while holding focus often enough to want the deferred option, or the keyed helper gains a `reset(key)` that rebuilds in place, which would make forgetting the wrong tool for resets.
