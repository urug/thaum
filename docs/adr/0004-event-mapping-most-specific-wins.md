# 4. event_mapping picks the most specific entry, not the first declared

Date: 2026-12-21
Status: accepted

## Context
`event_mapping` keys are Event classes or Modules matched with `is_a?`, so one Event can match several entries. Today the first match wins, checking a class's own entries in declaration order and then its parent's. A general entry therefore shadows any specific one after it: `AuditedFormPanel < FormPanel` mapping `Thaum::Event => :audit` stops `FormPanel`'s `Button::PressedEvent => :pressed` from ever being called, and the same happens within one class when a general entry is declared first. The startup check skips shadowed entries, so nothing warns. `key_mapping` has no such problem: a chord matches exactly, and a subclass overrides a parent's entry by remapping that chord. `event_mapping` is in Unreleased, so no released app depends on the order.

## Options
- **Most specific wins** (chosen): the entry whose key comes earliest in the Event's `class.ancestors` is called; when a subclass and its parent map the same key, the subclass's entry wins. Every entry can fire, declaration order stops mattering, and overriding a parent's entry works as it does for `key_mapping`, by mapping the same key. It costs the subclass catch-all: a subclass can no longer put one general entry in front of its parent's specific ones, and must map each Event it wants to take over.
- **Declaration order, subclass first** (as built): the same first-match rule as Ruby's `rescue` and `case`, already documented and tested, and it lets a subclass intercept every Event with one general entry, which suits auditing or logging. It lost because a shadowed entry is silent dead code, the docs have to warn readers to put specific classes first, and the catch-all can't fall back to the parent's mapping anyway: calling `on_event(event)` from a mapped method skips the mapping table.
- **Declaration order, but raise `KeyMappingError` on a shadowed entry**: keeps the familiar first-match model and turns the silent failure into a loud one at class load. It lost because it bans the subclass catch-all outright, which was declaration order's one advantage, while keeping users reasoning about order.

## Decision
`Concerns::Delivery#thaum_deliver_event` calls the mapped method of the entry whose key is earliest in the Event's ancestors (its `singleton_class.ancestors`, so a Module `extend`ed onto the Event ranks first; a key only an overridden `is_a?` claims ranks last), with a subclass's entry beating its parent's for the same key, or `on_event` when no entry matches. A class still can't map the same key twice. The startup check covers every entry except a parent's entry for a key its subclass remaps.

## Consequences
- Easier: no ordering rule to document, no dead entries, one override story for `key_mapping` and `event_mapping`.
- Harder: an app that wants a subclass to see every Event first has to map each Event class it wants to take over, the parent's included; overriding `on_event` doesn't help, since it sees only Events no entry maps, inherited entries included. The "Events" section of docs/mappings.md, the reachable-entry logic in `Concerns::Delivery`, and its tests have to change.
- Revisit if: users keep asking for a subclass catch-all over a parent's mappings, in which case add an explicit opt-in rather than bringing order back.
