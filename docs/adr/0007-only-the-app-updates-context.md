# 7. Only the App updates the context

Date: 2026-12-22
Status: accepted

## Context
`App#update_context(hash)` replaces the whole context and hands the new snapshot to every mounted Sigil, Octagram and Overlay. It does not merge. It was public, so any node holding `@thaum_app` could call it, and the code supported that: the Unreleased CHANGELOG fixes a node whose own `on_mount` called it so that the node got `on_update` once, not twice. But a node that calls it has to rebuild the whole snapshot, and it can't do that reliably. It doesn't know the App's other keys, nothing public reads the current context, and two nodes that each rebuild the snapshot from the last one they saw drop each other's change with no error. A SettingsSigil calling `@thaum_app.update_context(theme: :dark)` silently drops `user`.

## Options
- **Only the App calls `update_context`. A node that wants app-wide state changed emits an Event, and the App's `event_mapping` target or `on_event` builds the whole snapshot** (chosen). The App holds every key, so nothing gets dropped. This works the same way as Actions, which report through Events, and as `Overlay#conclude`, which only the Overlay can call. Costs: a breaking change for any node that called `update_context`, and an Event class plus an App mapping for each change a node used to make directly.
- **Any node may call it, as the code allowed.** It needs no Event and no mapping, and the Unreleased fix for calls from `on_mount` already made it behave. Rejected because the snapshot is the whole context. Any caller other than the App is guessing at keys it doesn't own, and the lost change shows up later, somewhere else.
- **Make `update_context` merge into the current context, so nodes can send just their own keys.** This would fix the dropped keys without restricting who calls it. Rejected because the decision keeps replace-not-merge: with replace, the App can remove a key by leaving it out, and every snapshot is complete. The App would also no longer be the one place the context is decided.

## Decision
`Concerns::ContextUpdate#update_context` is defined under `private`, so it is private in every App. That follows `Overlay#conclude` (#139). App code calls it implicitly from `on_mount`, `on_event` and `event_mapping` targets (which may be private). A Sigil, Octagram or Overlay calling `@thaum_app.update_context(...)`, or code outside the App calling `app.update_context(...)`, raises `NoMethodError`. `test/test_internal_method_names.rb` pins ContextUpdate's public surface as empty. An App may still expose a public method of its own that calls `update_context`. The test suite does this: its test Apps define `change_context`. The test Harness deliberately has no entry point for setting the context, so that the test kit doesn't contradict the rule.

## Consequences
- Easier: the App is the only place to look for what the context holds and why it changed. Two nodes can't drop each other's keys. A node's request is an Event the App can map, ignore or combine with its own state.
- Harder: every node that called `update_context` needs an Event and an App mapping (there is an "Upgrading" entry). A node can't change the context from `on_update`, since `emit` raises there. It has to go through an App method or do the work later.
- The `@mounting` / `hand_update` bookkeeping in `ContextUpdate#thaum_mount_node` stays. An Event emitted from a node's `on_mount` reaches the App's mapping synchronously, so `update_context` still runs while that node is mounting. Without the `handed.equal?(@context)` guard, that node would get `on_update` twice. The emit-from-`on_mount` tests in `test/test_repartition_detach.rb` fail that way when the guard is removed.
- Revisit if: apps keep adding public App methods that only forward to `update_context`. That would mean nodes need a sanctioned way to ask, such as a framework-provided request Event.
