# 8. The theme is part of the decree

Date: 2026-12-22
Status: accepted; its key shape (a bare `:theme`) superseded by [ADR 0009](0009-thaum-reserves-one-decree-key.md)

## Context
An app had two app-wide channels. The theme was pulled: `App#theme` was a method the app overrode, and the Painter called it again every frame and passed the result to each `render(canvas:, theme:)`. The decree is pushed: only the App issues one (ADR 0007), it wholly replaces the last, it is deep-frozen, and every mounted Sigil, Octagram and Overlay gets `on_decree`. Two channels meant two ways to say "the app's state changed", and the theme's way had no event: `examples/theme_picker.rb` changed the theme by having `theme` read the list cursor during paint, so nothing but the Painter ever learned the theme had changed, and a Sigil that wanted to react to a theme switch (re-measure, reload a palette) had nothing to hook.

## Options
- **The theme is a reserved `:theme` key in the decree** (chosen): one channel. `decree(theme: :dracula, user: u)` takes a registered name, resolved through `Themes[]`, or a `Thaum::Theme`; a name that isn't registered, or any other value, raises `ArgumentError` at the `decree` call, not at render. The snapshot keeps what the App passed (`:dracula` stays a Symbol), so `on_decree` sees exactly what was decreed; `App#theme` returns the resolved `Theme`, and the Painter passes that to `render`. Before the first decree the theme is `Themes::DEFAULT`. It costs the replacement hazard: a decree replaces the whole snapshot, so `decree(user: u)` with no `:theme` key puts the app back on `Themes::DEFAULT` (`ansi_dark`, the terminal's own colors). Every decree has to carry the theme.
- **Keep the theme a pulled App method, separate from the decree** (as built): `def theme = Thaum::Themes[:nord]` is one line, needs no event plumbing, can't be forgotten in a later decree, and a theme computed from any state (`@list.current`) takes effect on the next frame without anyone telling anyone. It lost because it is a second app-wide channel with different rules from the first: pulled not pushed, mutable not frozen, read during paint where the decree is read in handlers. A theme switch reaches nothing but `render`, so no node can react to it, and a `theme` that reads widget state during paint couples painting to that state.
- **Theme in the decree, but a decree without `:theme` keeps the previous theme**: removes the hazard. It lost because it is a merge for one key, and the decree's rule is that it replaces, never merges; one exception would leave readers unsure which other keys survive.
- **Theme in the decree, and a decree without `:theme` raises**: makes the hazard loud. It lost because every decree in every app, those that never change theme included, would have to name one.

## Decision

_The key shape below is superseded: the theme is now `decree(thaum: { theme: :name }, ...)`, a bare `:theme` is the app's own data, and `ThemeOverrideError` names the `thaum:` form. See [ADR 0009](0009-thaum-reserves-one-decree-key.md)._

`Concerns::Decree#decree` checks `:theme` when the Hash has it and resolves it to a `Theme`; `App#theme` returns that theme, or `Themes::DEFAULT` when the current decree has no `:theme` or there is none yet, and `Runtime::Painter` paints with `App#theme`. `App#theme` is no longer a hook: an App, or a module it includes or prepends, that defines its own `theme` raises `Thaum::ThemeOverrideError` when it starts (`Runtime::Loop#start`, and so the test Harness), naming the `decree(theme: ...)` that replaces it. `render(canvas:, theme:)` is unchanged, so no Sigil changes.

## Consequences
- Easier: one channel to learn; a theme switch is an ordinary decree, so `on_decree` sees it; tests read the theme with `app.theme` as before.
- Harder: an app that issues decrees must include `:theme` in each one or fall back to the default, and every app that defined `theme` has to move it to a decree (`ThemeOverrideError` makes sure none is missed). Nothing guards against a later decree that forgets `:theme`: the replacement invariant in docs/domain/invariants.md, docs/themes.md and the Upgrading note say so, and the fallback to the terminal's own colors makes the mistake visible at once.
- Revisit if: apps keep losing their theme to a decree that leaves it out. Then the answer is a way to build the next decree from the last (`decree(**current, user: u)` made easy), not a merge.
