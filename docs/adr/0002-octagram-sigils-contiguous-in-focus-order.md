# 2. An Octagram's Sigils are contiguous in every focus_order

Date: 2026-12-21
Status: accepted

## Context
Tab is scoped: it steps through the units of the focused Sigil's innermost Octagram, and treats a nested Octagram as one unit, so an Octagram's Sigils are always visited together. `focus_next` and `focus_prev` walk the keyboard root's `focus_order` flat. When a `focus_order` interleaves an Octagram's Sigils with Sigils outside it (Panel A holding `a1`, `a2`, a sibling `b1`, App `focus_order` `[a1, b1, a2]`), the two disagree: Tab goes `a1 a2 b1`, `focus_next` goes `a1 b1 a2`. Since ADR 0001 every grouping is an Octagram, so any app that groups Sigils can hit this. Today Tab quietly approximates, placing the Octagram where its first listed Sigil is.

## Options
- **Raise `FocusOrderError` when a `focus_order` interleaves a nested Octagram's focusable Sigils with Sigils outside it** (chosen). It costs a breaking change for apps that interleave, and it gives up some orderings Tab could never honor anyway.
- **Keep the divergence**: `focus_order` is an exact sequence for `focus_next`/`focus_prev`, and Tab follows it as closely as one-Octagram-at-a-time allows. It's non-breaking and already shipped, it's documented in the CHANGELOG, and it lets programmatic focus visit any order. It lost because one `focus_order` then names two different sequences, and which one you get depends on whether the user pressed Tab or the app called `focus_next`. The approximation is silent.
- **Make `focus_next` scoped like Tab, so `focus_order` only ranks units**: no new error, and the two paths always agree. It lost because `focus_order` would accept an interleaved list and then not follow it. That is the same silent approximation, moved to both paths.

## Decision
Every `focus_order`, on an App, Overlay or Octagram, must list each nested Octagram's focusable Sigils as one unbroken run; otherwise `thaum_validate_focus_order_tree` raises `FocusOrderError`, as it does for a missing, unknown or duplicate Sigil. Tab and `focus_next` then visit the same sequence.

## Consequences
- Easier: Tab and `focus_next`/`focus_prev` always agree, so a `focus_order` means one thing. The "Octagram goes where its first leaf is" ranking in `thaum_focus_scope_units` stops being a fallback for bad input.
- Harder: apps that interleave must reorder their `focus_order` or regroup Sigils into different Octagrams. An order that genuinely needs to weave through a Panel can't be expressed.
- Revisit if: users need a Tab order that crosses an Octagram boundary and back, for example a form whose fields sit in two Panels but should alternate. In that case focus scoping itself is what needs to change, not this check.
