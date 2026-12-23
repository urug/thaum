# Layout

`partition` splits a rect with `vertical` (top to bottom) or `horizontal`
(left to right). Each `region` takes one size along that axis, `height:` in a
`vertical` and `width:` in a `horizontal`: an Integer, a percentage of the
parent (`"25%"`, rounded down), or `:fill`, a share of what the others leave.
`min:` and `max:` bound the result. A region's block returns a Sigil or
Octagram, lays out further with its own `vertical` or `horizontal`, or
returns `nil` to leave the region empty.
To put several Sigils where one is expected, package them in an Octagram;
grouping alone is enough, with no handlers or `render`. Placing anything
else in a region raises `Thaum::LayoutError`: an Overlay (`summon` it
instead), an App, or a class that includes `Thaum::Layout` without
`Thaum::Octagram`.

```ruby
def partition
  vertical(gap: 1) do
    region(height: 3)     { @header }
    region(height: :fill) do
      horizontal(gap: 2) do
        region(width: "30%") { @list }
        region(width: :fill) { @preview }
      end
    end
  end
end
```

`gap:` leaves that many cells between each pair of regions. The gaps come out
of the parent first, so percentages and `:fill` share what is left. Nothing
draws in a gap: the cells show whatever the enclosing Octagram painted, or
stay blank. When the fixed sizes leave less room than the gaps want, every
gap shrinks to the same smaller size, down to 0, and a gap never pushes a
region further along than it would be without one.

`padding:` on a region insets its child from the edges of the region: an
Integer for every side, or a Hash of `top:`, `right:`, `bottom:` and `left:`
(a side left out is 0). The region keeps its size in the split; only the
child's rect shrinks. Nothing draws in the padding, so it shows the enclosing
Octagram's background (or stays blank directly under the App), and mouse
events there are handled as on any space no Sigil covers. When the region is
too small, the padding is cut to fit, top before bottom and left before right,
and the child gets what is left, down to 0.

```ruby
region(width: :fill, padding: { left: 2, right: 2 }) { @body }
```

`align:` on `vertical` or `horizontal` says where the regions sit when they
don't use the whole axis: when none is `:fill`, or `max:` holds a fill back.
A `vertical` takes `:top` (the default), `:center` or `:bottom`, a
`horizontal` takes `:left` (the default), `:center` or `:right`, and centering
rounds toward the start. The space left over is drawn by nothing, like a gap.
Regions that use the whole axis, or overflow it, stay where they are. To center
a fixed-size box:

```ruby
vertical(align: :center) do
  region(height: 5) do
    horizontal(align: :center) { region(width: 30) { @box } }
  end
end
```

`:content` sizes a region to what its Sigil wants: `region(height: :content)`
in a `vertical`, `region(width: :content)` in a `horizontal`. The region's
block runs before the split is sized, so it must return the Sigil or Octagram
itself, not lay out with `vertical` or `horizontal` (that raises
`Thaum::LayoutError`). A content-sized region is sized like a fixed size, plus
its padding, but never gets more than the fixed and percentage regions leave:
content-sized regions take that room in order, and `:fill` regions share what
is left after them. `min:` and `max:` bound it as they bound any size.

On the other axis, `width: :content` in a `vertical` (or `height: :content` in
a `horizontal`) narrows the region to what the Sigil wants, cut to the parent,
and the region's `align:` places it: `:left`, `:center` or `:right` in a
`vertical`, `:top`, `:center` or `:bottom` in a `horizontal`. That is the only
size a region takes on the other axis, and `align:` on a region needs it.

```ruby
vertical(gap: 1) do
  region(height: :content) { @intro }   # a wrapped Text, as many rows as it needs
  region(height: 1, width: :content, align: :center) { @ok }   # a Button, centered
  region(height: :fill) { @log }
end
```

A Sigil (or Octagram) says what it wants by defining `content_size(width:,
height:)`. It is offered the parent's size inside the region's padding and
returns `{ width:, height: }`, like `Canvas#measure`, with an Integer for each
axis it knows and `nil` for one it doesn't. An Octagram's answer is its whole
size, its `partition_inset` included. `Text` (its wrapped lines at the
offered width), `Button`, `Checkbox`, `Spinner` and `RadioGroup` (a row
per item) answer both axes; `TextInput`, `ProgressBar` and `Rule` answer one
row (a vertical `Rule` one column). A `Rule`'s own `align:` places its title
on the line and has nothing to do with a region's `align:`. A node without `content_size`,
or one that answers `nil` for the axis, is sized as a `:fill` there, and on
the other axis spans the parent.


## Joining Panels

Box-drawing glyphs merge only where two borders land on the same cell, and
regions never overlap, so two Panels that touch share an edge only when both
opt in. Side by side, pass `join: :right` to the left Panel and `join: :left`
to the right one; stacked, `join: :bottom` to the upper and `join: :top` to
the lower. The seam's corners become tees (`┬`, `├`, `┼`), and a seam that
ends partway along an edge gets its T-junction there.

```ruby
def initialize
  @files   = Thaum::Panel.new(child: @list, title: "Files", join: :right)
  @preview = Thaum::Panel.new(child: @viewer, join: :left)
end

def partition
  horizontal do
    region(width: "30%") { @files }
    region(width: :fill) { @preview }
  end
end
```

Build Panels once, as here, not inside `partition`: each is a focus group,
and one built anew forgets its focus on every repartition (see
[Focus](focus.md)).

A join only one side declares draws the edge twice (`┌──┐──┐`), and Thaum logs it once.
