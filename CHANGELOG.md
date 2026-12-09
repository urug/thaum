# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- `Button` hover and pressed mouse states. Moving the cursor over a button highlights it (`theme.hover`), holding the left button shows the pressed color (`theme.pressed`), and releasing over the button emits `Button::PressedEvent` — the same activation path as Enter/Space. A press dragged away and released elsewhere does not activate. Disabled buttons ignore the mouse entirely. `Button#hovered?` and `#pressed?` are public.
- `Theme#hover` — background for hovered/focused interactive elements. Optional in `Theme.new` and defaults to `selection`, so existing themes and any hand-rolled `Theme.new` keep working unchanged.
- Scheduler — `after(seconds) { … }` (one-shot) and `every(seconds) { … }` (recurring) on any App, Sigil, or Octagram, replacing hand-rolled `on_tick` delta accumulators. Both return a `Thaum::Timer` with `cancel` / `cancelled?`. Timers advance from the existing tick dispatch path on the main thread — no timer threads, nothing added to the run loop's queue — so resolution is bounded by the tick interval and timers are fully deterministic under `Thaum::Test::Harness`. A recurring timer fires at most once per tick: after a stall (suspend/resume, a blocking handler) the backlog is dropped rather than replayed, while phase is preserved. A Sigil removed from the tree by `repartition` stops being ticked, so its timers go quiet with no unregistration. See `examples/scheduler.rb`.
- Reactive attributes — `rerenders_on :name` on any Sigil generates a public reader plus a writer that calls `request_render` only when the value actually changes (`==`, not `equal?`), replacing hand-rolled change-guarded setters. Null-safe before mount.
- Headless test harness — `require "thaum/test"` then `Thaum::Test::Harness.new(app, cols:, rows:)` drives a real app through the real run loop with no TTY and no background threads (fake terminal, synchronous event queue, inline Actions). Push `key`/`type`/`mouse`/`paste`/`tick`/`resize`; assert on `buffer`/`text`/`frames`/`focused`/`app`/`running?`. Block form `Thaum::Test::Harness.run(app) { |h| … }` restores the global `Thaum::Action` queue/pool on exit. Run-loop internals extracted into `Thaum::Runtime` (`start`/`process`/`drain`/`run`), which `RunLoop.run` now builds with real collaborators.
- Quick-start app entry points — `Thaum.app do … end` builds and runs an app from a block (an ordinary class body) in place of defining a named class, and `SomeApp.run` builds and runs an instance (forwarding the same options as `Thaum.run`). `Thaum.run(app)` remains the primitive for apps that need constructor arguments.
- Dev log console — `Thaum.log` writes a debug side channel to a file (`Thaum.run(app, log: path)`), so you can log without corrupting the TUI (stdout is the UI). Logger-style API (`debug`/`info`/`warn`/`error`, lazy block form, exception formatting); off by default; truncates on open. While a log is active, framework-internal warnings route to it instead of stderr — `safe_invoke` handler exceptions at ERROR, emit-guard warnings at WARN. Companion examples `log_reader.rb` (tails and colorizes the file live) and `log_generator.rb`. See `docs/logging.md`.

### Fixed

- `update_context` no longer freezes the caller's nested hashes and arrays. It copied only the top-level hash and then deep-froze in place, so after `update_context(a: h)` the caller's `h` was permanently frozen and later mutations raised `FrozenError`. Containers are now copied before freezing: subscribers still receive a deep-frozen snapshot, and the caller's objects are left alone.
- Non-ASCII keyboard input is no longer dropped. The escape parser discarded every byte ≥ 0x80, so typing `héllo` produced `hllo`. A complete UTF-8 sequence now becomes one `KeyEvent` whose `key` is the decoded, UTF-8-encoded character (Alt + a non-ASCII key works too), and `InputReader` extends a read that ends partway through a character, carrying any still-partial bytes into the next read, instead of splitting it. Invalid bytes (stray continuation, bad lead, overlong, surrogate, truncated) are dropped one at a time without raising. The remaining C0 controls are now reported instead of dropped: 0x00 is Ctrl-Space (`key: " ", ctrl: true`) and 0x1c–0x1f are Ctrl-`\` / `]` / `^` / `_`. Alt + a Ctrl key (`\e\x03`) now keeps its `ctrl` flag instead of arriving as plain Alt.
- `Button` and `Checkbox` no longer activate on Ctrl- or Alt-modified Space/Enter; those keys propagate to the parent like any other unhandled key. Previously Alt-Space (and, with the new Ctrl-Space reporting, Ctrl-Space) clicked the focused button.
- Pasted text is now UTF-8. `EscapeParser` accumulated bracketed-paste bytes in the BINARY encoding `readpartial` returns, so a `PasteEvent` for `"café"` raised `Encoding::CompatibilityError` when inserted into a UTF-8 string containing non-ASCII. The payload is now decoded once, when the event is emitted (so a multi-byte character split across reads survives), with invalid bytes scrubbed to U+FFFD.
- An unterminated bracketed paste (`\e[200~` with no `\e[201~`) no longer swallows input forever. Once the paste buffer reaches `EscapeParser::MAX_PASTE_BYTES` (1 MiB) it is emitted as a `PasteEvent` and parsing resumes; a late `\e[201~` then surfaces as a bare `:escape` key, like any stray paste-end.
- `TextInput` now handles paste: `PasteEvent` text is inserted at the cursor. Because the input is single-line, each run of line breaks (CR, LF, CRLF) becomes one space, tabs become a space, and other control characters are dropped. The event is consumed rather than bubbled.
- `repartition` on an Octagram (or any nested Layout) now updates the App's leaf list. It used to build a fresh list for the subtree only, so a Sigil the Octagram added could not be focused with `focus` or a click, and leaves outside the Octagram were treated as removed — `on_unmount` fired on them and, if focused, focus moved off them. The App's `focus_order`, which covers Octagram subtrees, is now re-validated too, so an App `focus_order` that omits a newly added focusable Sigil raises `FocusOrderError` instead of silently going stale.
- Resizing the terminal (and resuming after Ctrl-Z) now runs the same bookkeeping as `repartition`: Sigils that `partition` builds fresh are wired to the app and get `on_mount`, the ones they replace get `on_unmount`, and focus moves off a replaced Sigil instead of staying on a detached one. Previously a quick-start `Thaum.app` with a `TextInput` built inside `partition` stopped responding after a resize. Sigils that `partition` returns again (e.g. memoized with `||=`) keep their identity and are not remounted. `Layout#repartition` takes an optional `rect:`.
- `repartition` (and so resize and resume) now isolates each Sigil and Octagram lifecycle callback (`on_blur`, `on_unmount`, `on_mount`, `on_focus`) with `safe_invoke`, as the initial mount already did. A callback that raised used to abort the rest of the bookkeeping, leaving new Sigils unwired and nothing focused; it is now logged and the rest proceeds. A raising callback no longer propagates out of an explicit `repartition` call.
- When `repartition` rebuilds every Sigil into the same structure (same classes in the same focus order), as a resize does in an app that builds Sigils inside `partition`, focus now stays in the same slot instead of jumping to the first focusable Sigil. A structurally different layout still falls back to the first focusable Sigil.
- Resuming after Ctrl-Z now re-centers a centered modal at the resumed terminal size. Resize already did this. Resume kept the modal where it was before the suspend.
- Removing the focused Sigil with `repartition` now moves focus. Focus used to stay on the removed Sigil, which kept receiving typed keys. Focus now goes to the next surviving Sigil in the pre-repartition focus order (wrapping), or the first focusable Sigil in the new tree, or `nil` when none remain. `on_blur` fires before the removed Sigil's `on_unmount`, and the new focus is applied only after newly added Sigils are wired and mounted. While a modal is open, the focus it will restore on `hide_modal` is repaired the same way.
- `MouseEvent` with `action: :move` is now actually delivered. It was documented and parsed for, but unreachable: the terminal was put into button-event tracking (`\e[?1002h`), which only reports motion while a button is held, and the escape parser dropped button-less motion as invalid. Hover-driven Sigils were impossible as a result.
- `Text#content=` now requests a render. It was a plain `attr_accessor`, so content set off the input path — from a timer callback or an `Action` — never repainted unless the caller also called `request_render` by hand.
- `ProgressBar#value=` now requests a render. It was a plain `attr_accessor`, so a value set from an `Action` — off the input path, where nothing auto-dirties — never repainted.

### Changed

- Requiring `thaum` no longer monkeypatches `String#display_width` (it previously loaded `unicode/display_width/string_ext`). Thaum now measures width through an internal `Thaum.display_width`, which calls `Unicode::DisplayWidth.of`, with the same width semantics. Breaking for apps that called `"str".display_width` and relied on thaum to define it: call `Unicode::DisplayWidth.of(str)` instead, or `require "unicode/display_width/string_ext"` yourself.
- `Spinner#frame=`, `ProgressBar#value=`, `StatusBar#segments=`, and `Text#content=` are now generated by `rerenders_on`. Behavior change: assigning an equal value no longer repaints, so a single-frame `Spinner` and an unchanged `StatusBar#segments` stay quiet on tick. For a `Text` whose `content` is a callable, re-assigning the same lambda object no longer repaints — mutate the state it captures and call `request_render`, as before.
- The terminal now enables any-event mouse tracking (`\e[?1003h`) instead of button-event tracking (`\e[?1002h`), so `:move` events are reported while no button is held. This is what makes hover states possible; the cost is that the terminal streams a mouse event per cell crossed whenever the cursor moves. Dispatch already anticipated this — `:move` deliberately does not mark the app dirty, so an app that ignores hover does no extra rendering work.
- A focused `Button` now paints `theme.hover` as its background instead of `theme.pressed`, so focused, hovered, and pressed are three visually distinct states rather than two.
- `Spinner` now drives its animation with a scheduled `every` timer registered in `on_mount`, instead of accumulating deltas in `on_tick`. Behavior change: after a long stall a Spinner resumes from its current frame rather than fast-forwarding through the frames it missed.

## [0.2.1] - 2026-06-17

### Fixed

- `InputReader#stop` no longer blocks ~1s on quit; the reader thread is interrupted instead of left to time out.
- Escape sequences split across read boundaries are now coalesced instead of being mis-parsed as a stray Escape plus garbage keys. `InputReader#read_chunk` now extends the read whenever a chunk ends mid-sequence (CSI/SS3/SGR-mouse or a bare ESC), bounded by a timeout and an extend cap.
- Centered/right-aligned wrapped text drawn at an x-offset is now positioned against the offset content area instead of the full canvas width.

### Added

- Honor the `NO_COLOR` environment variable — when set and non-empty, color output is disabled.

### Changed

- Moved `Thaum::Concerns::Layout` back to `Thaum::Layout`. Includes in `App`, `Octagram`, and downstream code should reference the top-level module.
- `Thaum::Action` raises a clear `Thaum::Error` when a background method is called outside a running app, instead of a `NoMethodError` on nil.
