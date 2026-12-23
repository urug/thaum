# 9. Thaum reserves one decree key

Date: 2026-12-23
Status: accepted

## Context
ADR 0008 put the theme in the decree under a bare `:theme` key, beside the app's own keys, and `decree` raised `ArgumentError` on a `:theme` that isn't a registered name or a `Theme`. That took a name away from apps: one whose decree already carried a `:theme` of its own (`decree(theme: "dark")`, read in `on_decree`) then raised, and each framework key added later would break apps the same way. ADR 0008 never weighed the collision.

## Options
- **One reserved key, `:thaum`, holding a Hash of the framework's settings** (chosen): `decree(user: u, thaum: { theme: :dracula })`. Thaum takes exactly one name from apps for good, and future framework settings go inside it. The Hash may hold only the keys Thaum knows (today `:theme`), so `thaum: { them: :nord }` and `thaum: :nord` raise `ArgumentError` at the `decree` call, the way a bad theme does. Every other key is the app's, a bare `:theme` included: Thaum neither checks nor reads it. It costs a level of nesting at every call site and in readers (`decree.dig(:thaum, :theme)`), and replacement still covers the nested Hash: a decree without `:thaum`, or with `thaum: {}`, falls back to `Themes::DEFAULT`.
- **Previous option, a bare `:theme` (ADR 0008)**: the shortest call site, and the theme read like any other app-wide state. It fit while the theme was the only framework key and no app was thought to use the name. It was replaced because it raises in apps that already used `:theme`, and every later reserved key would repeat the break.
- **Prefixed flat keys (`:thaum_theme`)**: as flat as 0008, so call sites and `on_decree` read the same as before, and a collision is unlikely. It lost because each framework key still takes a top-level name, so the namespace stays shared and grows with every new key.
- **Framework settings as a keyword, outside the app's Hash** (`decree({ user: u }, theme: :dracula)`): it keeps the app's Hash entirely the app's. It lost on two counts. Ruby binds a braceless `decree(theme: "dark")` to the keyword, so the collision comes back unless every caller writes braces. And `on_decree` would either stop seeing the theme, which undoes 0008's reason for moving it into the decree, or get the settings merged back in, which is option one with extra rules.
- **A constant as the key (`Thaum::THEME => :dracula`)**: an object key no app can hit by accident, and still flat. It lost on how it reads: a `=>` among keyword-style keys at every call site, and `decree[Thaum::THEME]` in every reader.

## Decision
`Concerns::Decree#decree` reads the theme only from `hash[:thaum][:theme]`. `:thaum` must be a Hash whose keys are all in `DecreeInternals::THAUM_KEYS` (`[:theme]`), checked before anything changes. A bare `:theme` gets no special treatment. `on_decree` still gets exactly what was decreed, `:thaum` included, and the fallback is still `Themes::DEFAULT`. This replaces ADR 0008's key shape only. Its decision that the theme belongs in the decree, and its replacement rules, stand.

## Consequences
- Easier: an app's keys are its own, apart from `:thaum`. A new framework setting is a new key in `THAUM_KEYS`, not a breaking change for apps.
- Harder: every theme decree is nested one level deeper. An app's leftover `decree(theme: :nord)` (written against 0008 before release) now draws in `ansi_dark` without raising. Like a forgotten theme, the mistake shows at the next paint.
- Revisit if: framework settings outgrow a plain Hash, and per-key validation or defaults call for a value object (`Thaum::Settings`) under the same `:thaum` key.
