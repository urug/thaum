# Colors and themes

A Sigil option that takes a color, such as `Spacer.new(bg:)`, accepts a theme
token or a raw color. A token names one of a `Theme`'s colors, such as
`:bar_bg` or `:error_fg`. Tokens are looked up in the current theme on every
render, so switching themes recolors them. A raw color is a `"#rrggbb"` String
or a `["#rrggbb", :ansi_name]` pair, where the ANSI name (or `:default`, the
terminal's own color) is used at 16 colors.
`LogView#append(style:)` takes a `Rendering::Style`, or a token used as the
foreground, and so does each run of a styled line
(`append([["WARN ", :warning_fg], ["slow", nil]])`). A Text over a colored surface can match it with `bg:` (e.g.
`Text.new(content: "Ready", bg: :bar_bg)`), and `fg:` sets its text color;
`fg: :bar_fg` is the color `StatusBar` and `Tabs` use for text on `bar_bg`.
A theme that doesn't set `bar_fg` gets its `fg`.

`Canvas` and `Rendering::Style` have no theme, so they only take raw colors.
There, a Symbol is an ANSI color name (`Style.new(fg: :red)`). In a Sigil
option a Symbol is always a token, and anything else, `:red` included, raises
`ArgumentError` when the Sigil is built.

A Sigil of your own can follow the same rule:

```ruby
def initialize(fg: nil)
  @fg = Thaum::Theme.check_color!(fg, name: "Badge fg:") # raises on a typo, once
end

def render(canvas:, theme:)
  canvas.text(content: "new", fg: theme.resolve(@fg) || theme.accent)
end
```

## Choosing the app's theme

The theme is part of the App's decree (ADR 0008). It goes under `:theme` in
the Hash at the decree's one reserved key, `:thaum` (ADR 0009), and takes a
registered name or a `Thaum::Theme`:

```ruby
class MyApp
  include Thaum::App

  def on_mount = decree(thaum: { theme: :nord }, user: nil)
end
```

A decree issued from `on_mount` is in place for the first paint. Before the
App's first decree, the theme is `Themes::DEFAULT` (`ansi_dark`).

To switch theme while the app runs, issue a new decree. A Sigil that lets
the user pick one emits an Event, and the App's mapping builds the decree,
as for any other app-wide state (see `examples/theme_picker.rb`):

```ruby
event_mapping ThemeChosenEvent => :theme_chosen

def theme_chosen(event) = decree(thaum: { theme: event.theme }, user: @user)
```

A decree replaces the last whole, so **every decree must name the theme**.
`decree(user: u)` with no `:thaum` key, or `thaum: {}` with no `:theme` in
it, puts the app back on `Themes::DEFAULT`, not on the theme the last decree
named. An app that keeps its theme in an instance variable passes it each
time: `decree(thaum: { theme: @theme }, user: u)`.

A name that isn't registered (`decree(thaum: { theme: :draculla })`), or any
value that is neither a Symbol nor a `Theme` (a String or `nil` included),
raises `ArgumentError` at the `decree` call, and the last decree stays. So
does a `:thaum` value that isn't a Hash, or a key in it Thaum doesn't know
(`thaum: { them: :nord }`).

Every key but `:thaum` is the app's own. A bare `:theme`
(`decree(theme: "dark")`) is the app's data like any other: Thaum doesn't
check it or read it, so it sets no theme, and `on_decree` gets it as given.

`on_decree` gets the decree as the App passed it, so
`decree.dig(:thaum, :theme)` holds the name (`:nord`) when the App gave a
name; `dig`, because a decree may leave `:thaum` out. `App#theme` returns the
resolved `Theme`, and `render(canvas:, theme:)` gets that same `Theme` on
every paint.

`App#theme` is a reader, not a hook. An App that defines its own `theme`, in
the class or in a module it includes or prepends, raises
`Thaum::ThemeOverrideError` when it starts.

## Custom themes

`Thaum::Theme.new` takes ten colors. The other tokens are optional, and each
one you leave out is copied from another token when the theme is built:

| Token | Copied from |
| --- | --- |
| `hover` | `selection` |
| `success_fg`, `warning_fg`, `error_fg`, `info_fg` | `accent` |
| `muted_fg`, `disabled_fg` | `dim` |
| `bar_fg` | `fg` |
| `match_fg` | `accent` |

`Thaum::Theme.tokens` lists every token, in declaration order.

The copy happens once. A `Theme` holds a color for every token, and `with`
changes only the tokens you name, so `theme.with(fg: "#ffffff")` keeps the
old `bar_fg`. When you change a token, also pass the ones that should follow it:

```ruby
theme = Thaum::Themes[:nord]
lighter = theme.with(fg: "#ffffff", bar_fg: "#ffffff")
```

## Built-in themes

Each is picked by name, as in `Thaum::Themes[:tokyo_night]`:

| Family | Names |
| --- | --- |
| Catppuccin | `catppuccin_mocha`, `catppuccin_macchiato`, `catppuccin_frappe`, `catppuccin_latte` |
| Tokyo Night | `tokyo_night`, `tokyo_night_moon`, `tokyo_night_day` |
| Rosé Pine | `rose_pine`, `rose_pine_moon`, `rose_pine_dawn` |
| Kanagawa | `kanagawa_wave`, `kanagawa_dragon`, `kanagawa_lotus` |
| Nightfox | `nightfox`, `dayfox`, `dawnfox`, `duskfox`, `nordfox`, `terafox`, `carbonfox` |
| Ayu | `ayu_dark`, `ayu_mirage`, `ayu_light` |
| Gruvbox | `gruvbox_dark`, `gruvbox_light`, `gruvbox_material_dark`, `gruvbox_material_light` |
| Solarized | `solarized_dark`, `solarized_light` |
| Everforest | `everforest_dark`, `everforest_light` |
| One | `one_dark`, `one_light` |
| GitHub | `github_dark`, `github_light` |
| Night Owl | `night_owl`, `light_owl` |
| Flexoki | `flexoki_dark`, `flexoki_light` |
| ANSI | `ansi_dark` (the default), `ansi_light`: the terminal's own colors |
| Others | `dracula`, `iceberg_dark`, `material`, `monokai`, `nord`, `oxocarbon`, `palenight` |

Each theme's colors come from its official palette, credited in its file
under `lib/thaum/themes/`. Where a color failed Thaum's contrast rules it was
replaced by another of the palette's colors or lifted in lightness, keeping
its hue, with a comment saying so.

## Registering themes

`Thaum::Themes.register` adds themes by name, next to the built-ins. Each
value is a Hash of colors, as `Theme.new` takes them, or a built `Theme`:

```ruby
Thaum::Themes.register(
  harbor: {
    bg: "#0f1a24", fg: "#d6e2ec", accent: "#4fb3d9", border: "#2a3a48",
    dim: "#5b6d7c", selection: "#1f3142", selection_fg: "#ffffff",
    pressed: "#0a131b", input_bg: "#13212d", bar_bg: "#0a131b"
  },
  harbor_bright: Thaum::Themes[:nord].with(accent: "#ffb454", match_fg: "#ffb454")
)

class MyApp
  include Thaum::App

  def on_mount = decree(thaum: { theme: :harbor })
end
```

`Themes[name]` returns a registered theme, `Themes.names` lists the built-ins
alphabetically and then yours in the order you registered them, and
`Themes.to_h` returns them all by name. A Hash with String keys works too, so
a palette of hex colors read from YAML or JSON can be passed as it is. A
named color arrives from there as a String (`"blue"`) and raises: turn it
into a Symbol (`:blue`) first.

Every theme is checked when it is registered: a missing or unknown token, a
value that isn't a color the renderer can draw,
text that doesn't contrast enough with its background (see
`Themes::CONTRAST_RULES`), or a name that is already taken, a built-in's
included, raises `ArgumentError` naming the theme. A call that raises
registers none of its themes.

`Themes.unregister(name)` removes a theme you registered, for a test that
registers one to call in its teardown. Built-in themes can't be removed.

Each built-in theme is a file under `lib/thaum/themes/` that makes the same
`register` call.

## Themes in the terminal's own colors

`ansi_dark`, the default theme, and `ansi_light` use no hex. Their colors are
the terminal's 16 named colors and `:default`, so an app matches however the
user has themed their terminal. `fg` and `bg` are `:default`, the terminal's
own text and background. `ansi_dark` uses the bright colors (`:bright_blue`
accent), which read better on a dark background, and `ansi_light` the normal
ones (`:blue` accent). An app whose decree names no theme gets `ansi_dark`; to
keep a hex palette, name one: `decree(thaum: { theme: :catppuccin_mocha })`.

The terminal picks the actual colors, so nothing can tell how far apart two of
them are. Highlighted state (a selected row, the active tab, a hovered or
focused Button, a focused Panel's border) is drawn as reverse video instead,
at every color depth, as hex themes already are at 16 colors. A selected row is
`selection_fg` on `selection`, both `:default`: the terminal's own colors,
swapped. The renderer reverses any highlighted cell whose fg or bg is a named
color, so a theme of your own in named colors gets the same treatment.
Because `selection` and `hover` are `:default`, the same as `bg`, they show
only through that reverse video: a `Text` or `Spacer` with `bg: :selection`
or `bg: :hover`, which draws no highlight, looks like plain background in
these themes.

`Themes::CONTRAST_RULES` only checks hex colors, so it never rejects a pair
that has a named color in it.
