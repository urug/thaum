# 12. A tick never asks for a frame by itself

Date: 2026-12-29
Status: accepted

## Context
A frame follows only what comes from outside the loop: a key, paste, mouse press, release, drag or scroll, a resize, or an Event an Action pushes onto the queue (`Runtime::Loop#process` paints if dirty after each). A **Tick** doesn't: a **Timer** firing and an `on_tick` running leave the screen as it was until something asks with `request_redraw` or a `redraws_on` writer. Since every **Frame** draws every node (see the frame invariant), the only open question is when a frame happens, never what it draws. The cost shows up as a StatusBar whose `render` reads `@app.cart.count` without declaring it: a key that adds an item shows the new count, the same add from an `every(5)` timer shows the old one until something else asks for a frame. That looks like a bug, and marking every tick that fired a timer dirty looks like the fix.

## Options
- **Writers ask; ticks don't** (chosen): the stock writers that timers drive already ask (`Text#content`, `Spinner#frame`, `ProgressBar#value`, `StatusBar#segments` are `redraws_on`, and a `redraws_on` writer asks only when the value changes), so a timer that writes through them gets its frame and one that changes nothing draws nothing. Timers and `on_tick`, which `docs/timers.md` calls equals, follow the same rule as mouse `:move`. It costs the footgun above: app state a `render` reads without declaring it needs a `request_redraw` from the timer, and only the frame invariant and docs say so.
- **One frame after any tick in which a timer fired**: at most one extra frame per tick, coalesced, and presenting writes only changed cells, so the terminal cost is small; it removes the stale-screen footgun for timers without apps declaring anything. Lost because it splits timers from `on_tick` (an `on_tick` that adds up `event.delta` would still have to ask, so the rule becomes "timers get a frame, ticks don't"), because a timer that changes nothing visible (an autosave `every(30)`, polling a file) still pays a full paint of every node, and because a frame count in `Test::Harness#frames` would then depend on which timers happen to fire rather than on what changed. The project has twice taken out frames nothing asked for: #39 stopped repainting the whole app on every mouse move, and #168 stopped a `request_redraw` from `render` from drawing a frame every tick.
- **A frame after every timer firing**: the same as the last option without coalescing; several timers due on one tick would paint several times for one screen.

## Consequences
- Easier: one rule for every source inside the loop (timers, `on_tick`, mouse `:move`, an Action's own writes, an Event a node emits from any of those), and a frame count that tracks what changed.
- Harder: an app's own Sigil whose `render` reads state a timer writes must declare it with `redraws_on` or call `request_redraw` from the timer.
- Revisit if: the Painter stops drawing every node on every frame (a per-node dirty record would make a free frame after a timer cheap enough to reconsider), or the stale-screen mistake keeps showing up in apps despite the docs.
