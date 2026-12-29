# Timers

An App, Sigil or Octagram can schedule work with `after(seconds) { … }` (once)
or `every(seconds) { … }` (repeating). Both return a `Timer`; keep it to
`cancel` it.

```ruby
def on_mount
  @clock = every(1) { @time.content = Time.now.strftime("%T") }
end
```

Use `after` and `every` for "in N seconds" and "every N seconds". Use
`on_tick` for work done on every tick that reads `event.delta`, such as the
elapsed time `examples/stopwatch.rb` adds up, or polling something each step;
both are first-class, and neither replaces the other.

Timers advance on ticks, so they run only while the app is running, and the
tick interval bounds their resolution. A timer fires at the first tick at
least its seconds after it was scheduled (or after its node mounted, if that
was later), never sooner, and at most one tick late. Under
`Thaum::Test::Harness` they are deterministic: they advance only on `h.tick`.
See [Testing](testing.md).

A timer runs only while its node is in the tree. Unmounting a node cancels
its timers right after its `on_unmount`, so schedule recurring timers in
`on_mount`: one scheduled in `initialize` is cancelled at the first unmount
and nothing recreates it. A node that has left the tree, or is inside its
own `on_unmount`, schedules nothing: `after` and `every` warn and return a
cancelled Timer. A node not yet mounted may schedule, whether it is new or
back in the tree and about to mount; its timers start when it mounts. An App
schedules until it shuts down: from its own `on_unmount` on, nothing ticks
again, so `after` and `every` warn and return a cancelled Timer there too, and
the timers it already holds are cancelled once that `on_unmount` returns.

Schedule only on the main thread, the one running the app: from a handler, a
hook, `on_tick` or another timer's block. From any other thread, such as an
Action's, `after` and `every` warn and return a cancelled Timer, since a tick
on the main thread advances and cancels the same timers. An Action that wants
something done later emits an Event, and the handler that receives it
schedules. Under `Thaum::Test::Harness` an Action runs inline on the test's
thread, so it schedules there; read Actions for `after` / `every` rather than
counting on a test to catch one.
