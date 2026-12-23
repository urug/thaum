# Text fields: placeholder, password and validation

`TextInput` takes keywords for the things a form field needs, and works as
before without them:

```ruby
Thaum::TextInput.new(placeholder: "Ada Lovelace", max_length: 30)

pin = Thaum::TextInput.new(
  placeholder: "4 to 6 digits",
  mask: "*",                  # password mode
  accept: /\d/,               # typing and pasting add digits only
  max_length: 6,
  validate: ->(v) { "needs at least 4 digits" if v.length < 4 }
)
pin.valid? # => false
pin.error  # => "needs at least 4 digits"
```

- `placeholder:` is drawn in `theme.muted_fg` while the value is empty. It is
  never part of `value`. `placeholder=` changes it.
- `mask:` draws one copy of a single-column character for each grapheme
  cluster in place of the value, so a wide character doesn't show as wider.
  `value` still returns the real text. `inspect`, `pp`, and the events the
  field emits print `[masked]` in place of the value, so a password doesn't
  reach the "unhandled event" warning or a debug print. `input.mask = nil` shows
  the text, for a show-password toggle.
- `accept:` is a Regexp, or anything that responds to `call`, tested against
  each grapheme cluster typed or pasted. A typed character it rejects is
  ignored, and a paste keeps only the clusters it accepts.
- `max_length:` caps the value at that many grapheme clusters. Typing stops
  there, and a paste is cut to fit.
- `validate:` gets the whole value and returns `nil` or `true` when it is
  valid, a String saying why when it isn't, or `false` for invalid with no
  reason. `valid?` and `error` ask it about the current value, and an invalid
  value is drawn in `theme.error_fg`. It runs on every call and render, so it
  can compare against another field (a password confirmation) but should be
  cheap.

`accept:` and `max_length:` only guard typing and pasting. A value the program
sets (`new(value:)`, `value=`, `clear`) is kept as given, and `validate:` is
what judges it.

Every edit that changes the value emits `TextInput::ChangedEvent` with the
new `value`: a typed character, Backspace, Delete or a paste. A key that
changes nothing, `new`, `value=` and `clear` emit nothing, as `Checkbox` emits only for
a toggle the user made. Enter still emits `SubmittedEvent`, valid or not.
The default `App#on_event` ignores `TextInput::ChangedEvent`, because it fires
on every keystroke, so an App only hears about edits when it asks. Other
unhandled events, `Checkbox::ChangedEvent` included, still warn. To hear about
edits, map the event, as `examples/text_input.rb` does:

```ruby
event_mapping Thaum::TextInput::ChangedEvent => :show_pin_status

def show_pin_status = @status.content = @pin.error.to_s
```

