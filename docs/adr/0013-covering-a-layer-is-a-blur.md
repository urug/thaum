# 13. Covering a Layer is a blur

Date: 2027-01-01
Status: accepted

## Context
An **Overlay** that takes the keyboard blurs the focused **Sigil** of the Layer below and, when it ends, focuses it again if it can still take focus, through the same `on_blur` / `on_focus` a Tab or a click runs; the **Focus** entry says a covered Layer has no focused Sigil, only a remembered one. Neither hook takes an argument, so app code can't tell "the user left this field" from "a dialog covered it": an EmailInput that validates in `on_blur` flags `ada@` the moment F1 opens a help Overlay. No stock Sigil overrides either hook (they draw focus by reading `focused?` in `render`), so the choice only shapes app code. Overlays have not been released, so what covering does to the hooks is still free to choose; the hooks themselves shipped before 0.5.0.

## Options
- **Covering blurs, and `Sigil#in_keyboard_layer?` tells the cases apart** (chosen): the **Keyboard layer** changes before the covered Sigil's `on_blur` runs, so the reader is false there and true for a Tab, a click, `focus` from code, the Sigil's own Overlay ending and a repartition removing it; an `on_blur` that cares starts with `return unless in_keyboard_layer?`. It keeps the Focus entry and the hooks' signatures, and matches the browser, where a modal `<dialog>` taking focus fires `blur` on the input beneath and code asks `relatedTarget` or `document.hasFocus()` why. It costs every app `on_blur` that validates or commits a guard line it has to know to write.
- **`on_blur(reason)` / `on_focus(reason)`**: the hook says why, so nobody has to know about a reader, and covering, Tab, click and removal could each get their own reason. Lost because every zero-argument override apps wrote since the hooks shipped would raise `ArgumentError` unless the framework checks arity on each call, and the reader gives the one distinction apps asked for without breaking anything.
- **Covering doesn't blur; `on_covered` / `on_uncovered` instead**: validate-on-blur just works, and a Sigil keeps its focus under a dialog the way a text field keeps its caret in a window behind another. Lost because it contradicts the Focus entry settled in the same session: a focused Sigil would sit in a Layer that doesn't hold the keyboard, so "the focused Sigil gets keys first" and "the focused Sigil is in the Keyboard layer" both stop holding, and every focus rule would need a covered case.
- **Covering blurs, and nothing is added**: no new API; apps validate on submit. Lost because nothing public answers whether a Sigil's Layer holds the keyboard (`thaum_keyboard_root` is internal), so an app that wants validate-on-leave has no way to write it.
- **A final `on_blur` when a covered Sigil's Layer ends**: a guarded `on_blur` would also run for field x in Overlay A when A is dismissed while Overlay B, summoned by the App, covers it. Lost because x was already blurred by the cover, so a second blur with no `on_focus` between breaks the alternation a blink timer or any paired state relies on, and `on_unmount` already runs for x on that path.

## Consequences
- Easier: one focus model (a covered Layer has no focused Sigil) with unchanged hook signatures; `in_keyboard_layer?` answers for any Sigil, focused or not.
- Harder: app code has to know to guard `on_blur`, and cleanup that must run however it leaves the tree goes in `on_unmount` (quitting unmounts nothing), since a Sigil whose Layer ends while covered gets no second blur (both in `docs/focus.md` and the covering invariant).
- Revisit if: Octagrams get `on_focus` / `on_blur` (focus entering or leaving a group), which would have to settle whether covering blurs a group too; or apps keep writing unguarded validate-on-blur despite the docs.
