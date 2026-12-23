# 6. Built-in widgets pass an arrow on when they can't move further

Date: 2026-12-22
Status: accepted

## Context
A focus group moves focus on an arrow only when the arrow reaches it (ADR 0005), after the focused widget and any plain Octagram between them have had it. Every built-in widget that used arrows consumed them even when it had nowhere to go: Select, RadioGroup and MultiSelect (`ChoiceList`), Table and TreeView clamped their cursor, LogView and ScrollView their scroll, TextArea and TextInput their caret, and Tabs wrapped. Inside a group that traps focus: ↓ on a RadioGroup's last item would never reach the Panel, so arrow navigation would stop at the first list. A widget that hands its arrow on looks like a bug from the widget's code alone, and Tabs keeping its wrap looks like one it missed.

## Options
- **Every built-in widget passes an unmodified arrow on (`emit`) when it can't move that way, wherever it sits; Tabs keeps its wrap** (chosen). Lists and Table on their first or last row or when empty, TreeView on its first or last visible node, and ← on a collapsed top-level node or → on a leaf, LogView and ScrollView scrolled to that edge, TextArea on its first or last visual row or at the very start or end of its text, TextInput at the start or end. Modified arrows, Page Up/Down and Home/End clamp as before. Costs: a breaking change for every App or Octagram that maps `:up`, `:down`, `:left` or `:right` above one of these widgets, since the mapping now fires at the edge; holding an arrow past the end of a list carries focus out of it; TextArea's ↑ on its first row no longer jumps to the start of the text, and LogView's ↓ at the bottom while paused no longer resumes following.
- **Pass arrows on only inside a focus group.** Not breaking for an app with no group, which is every app written before groups existed. Lost because a widget would behave differently depending on where it sits: the same Select would hold ↓ at its last item in one place and give it up in another, and every widget would have to look at its ancestors to know which. The design rules that out.
- **Tabs passes ←/→ on at its ends like the rest.** One rule with no exception. Lost because wrapping is what a page switcher is for, and apps cycle pages with it (`examples/tabs.rb` here, and `theme_picker` on the `themes` branch); Tabs has nothing inside a group to hand focus to that a wrap would block.

## Decision
`ChoiceList` (RadioGroup, MultiSelect), `Select`, `Table`, `TreeView`, `LogView`, `ScrollView`, `TextArea` and `TextInput` emit an arrow with no Ctrl, Alt or Shift when it can't move their cursor, caret or scroll, without changing their state; `Tabs` is unchanged. TextArea's edge is the visual row, as `move_vertical` counts rows, and with a selection no arrow is at an edge, since it collapses the selection. ScrollView's ↓ edge is the last page once it has rendered, and the last row before.

## Consequences
- Easier: arrow navigation crosses lists, tables, trees and text fields inside a group with no per-widget opt-in, and an app's own widget can join in by emitting an arrow it can't use, as the `TodoList` in docs/mappings.md ("What isn't mapped, and falling through") does.
- Harder: an App or Octagram `:up`/`:down`/`:left`/`:right` mapping above a built-in widget fires at the widget's edge (an "Upgrading" entry); key repeat can overshoot a list's end into the next widget.
- Revisit if: overshoot from key repeat turns out to be the common complaint (tell repeats from fresh presses before passing on), or apps keep wrapping widgets to swallow edge arrows (add a per-widget option).
