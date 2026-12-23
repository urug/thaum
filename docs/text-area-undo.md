# Undo in a TextArea

`TextArea` keeps an undo history of its edits. Ctrl-_ undoes, and most
terminals send the same byte for Ctrl-/ and Ctrl-- (readline's undo keys), so
those undo too. Ctrl-Y redoes, and so does Ctrl-Alt-_ (Emacs's `C-M-_`).
Ctrl-Z can't undo, because Thaum reserves it to suspend the app.

These edits each make one undo step:

- A run of typed characters. The run ends at a cursor move (keys or mouse), at
  a pause of more than a second, at a line break, or at a different kind of
  edit.
- A run of Backspaces, or of Deletes, which can cross line breaks.
- Each line break, paste, cut, and edit that replaces a selection.

Undo puts the text back with the cursor and selection the edit found, so
undoing a cut selects the text again. Redo moves the cursor to where the edit
left it. A new edit clears what there was to redo. The history keeps the last
100 steps. A step holds only the lines it changed, so a long session doesn't
make it grow past that. Assigning `value=` (or calling `clear`) replaces the
document and empties the history. Undo and redo emit no event, because an edit
doesn't either.

Apps can call `undo`, `redo`, `can_undo?` and `can_redo?`. `undo` and `redo`
return `false` when there's nothing to do. To bind other keys, pass
`undo_keys:` and `redo_keys:` (an empty list lets the keys bubble):

```ruby
Thaum::TextArea.new(undo_keys: [Thaum::KeyEvent.new(key: :f2)],
                    redo_keys: [Thaum::KeyEvent.new(key: :f3)])
```

