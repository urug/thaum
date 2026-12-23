# Copying to the clipboard

`App#copy_to_clipboard(text)` asks the terminal to put `text` on the system
clipboard, using the OSC 52 escape sequence. Because it travels in the
terminal's output stream, it works over SSH too. It returns `false`, and sends
nothing, when the app isn't running yet. Otherwise it returns `true` once the
sequence is written. OSC 52 has no reply, so `true` doesn't mean the copy
landed. `TextArea` copy and cut only emit `TextArea::CopiedEvent`, so wiring
them to the clipboard is one mapping:

```ruby
event_mapping Thaum::TextArea::CopiedEvent => :copy_text

def copy_text(event) = copy_to_clipboard(event.text)
```

The terminal decides whether the copy lands, and Thaum can't tell whether it
did:

- Not every terminal supports OSC 52, and some turn it off by default or ask
  first (iTerm2, for one, has a setting that lets apps access the clipboard).
- Terminals cap how much they accept, and a payload over the cap may be cut
  short or dropped. Base64 makes it a third larger than the text. When the
  base64 is over `Thaum::App::CLIPBOARD_WARN_BYTES` (100,000 bytes, about
  75 KB of text), Thaum still sends it but warns through its log (or stderr
  when there's no log). Small selections are fine; for megabytes, write a file
  instead.
- Inside tmux (`$TMUX` is set), Thaum asks tmux on the first copy how it is
  set up, and sends the sequence one way, never both:
  - With `set -g set-clipboard on`, it sends plain OSC 52. tmux keeps a copy
    as a paste buffer and forwards it to the outer terminal.
  - Otherwise, with `set -g allow-passthrough on` (or `all`), it wraps the
    sequence in tmux's DCS passthrough, which reaches the outer terminal but
    leaves tmux's buffers alone.
  - With neither (tmux's defaults are `external` and `off`), it sends plain
    OSC 52, which tmux drops, and warns once.

  The settings are read once per run, so restart the app after changing them.

