# 1. Layout is an aspect, not an entity

Date: 2026-12-21
Status: accepted

## Context
`Thaum::Layout` named two things: the ability to partition a rect into regions, shared by App, Overlay and Octagram, and a kind of node, a class that includes Layout and nothing else, placed in a region to group Members. That node kind drew nothing, handled no events, was transparent to dispatch and focus, and silently ignored any handler or lifecycle hook defined on it. Its only purpose was packaging: turning several Members into one object for an API that takes one (a Panel's `child:`, a Codex page) or for reuse. Inside a single `partition`, nested `vertical`/`horizontal` already groups without a class. Separately, an Overlay or App could be placed in a region and would half-work, keeping itself as its own root.

## Options
- **Layout is an aspect; a region holds a Member (Sigil or Octagram) or is left empty; an Overlay, an App or a class that includes Layout without Octagram raises `LayoutError` now** (chosen). It costs a breaking change for any app that groups with a Layout-only class or places an Overlay or App in a region. It also required fixing Tab first: an Octagram whose Sigils an ancestor's `focus_order` interleaved could drop one from the Tab cycle, and behavior-free Octagrams were about to become the normal way to group.
- **Keep a grouping-only node kind**, first named Arrangement, then "bare Layout". This option is cheap and non-breaking, and gives honest vocabulary for "placement only": no hooks to misuse, and transparency to focus scoping by construction. It lost because the name had no code behind it (`include Thaum::Layout` doesn't say Arrangement), it overlapped Octagram's real job of packaging Members, and it needed its own special cases (Codex focus broke on such pages, and the dead hooks needed a warning).
- **Same model, phased in**: warn when a Layout-only class or Overlay is placed in a region, and raise in a later release. This gives users a release to migrate and keeps their apps running in the meantime. It lost because the library is pre-1.0 with breaking changes already batched in Unreleased, and a warning would have left the Codex focus bug and the half-working Overlay in place for another release.

## Decision
Layout is the ability to partition a rect, not an entity: App, Overlay and Octagram have one. A region holds a Member, either a Sigil or an Octagram, or is left empty (its block returns `nil`). `Layout#thaum_check_member` raises `LayoutError` for an Overlay, an App, or a class that includes Layout without Octagram. A Layout-only class may still be partitioned on its own as a root.

## Consequences
- Easier: one way to group Members (an Octagram, with or without behavior), so a later handler or timer needs no mixin switch. The Codex focus bug and the half-working Overlay can't happen. The glossary needs no "bare Layout" term.
- Harder: upgrading apps must change `include Thaum::Layout` to `include Thaum::Octagram` on their grouping classes. Every Octagram is now a focus scope, so focus scoping has to stay correct for behavior-free ones too.
- Revisit if: a real use appears for a group that must be invisible to focus scoping or dispatch in a way an Octagram can't be, or if users mostly hit this error on grouping classes that would be clearer as inline `vertical`/`horizontal`.
