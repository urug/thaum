# Keeping a Sigil across partitions

`partition` runs again on every resize, resume and `repartition`, and Thaum
matches the old tree to the new one by object identity. A Sigil built inline
(`region { Thaum::TextInput.new }`) is a new object each pass, so the old one
is unmounted: typed text, the cursor, focus and timers are lost. Wrap it in
`sigil(key)`, available in any App, Overlay or Octagram:

```ruby
def partition
  horizontal do
    region(width: 10) { sigil(:save) { Thaum::Button.new(label: "Save") } }
    region(width: :fill) { sigil(:name) { Thaum::TextInput.new } } if editing
  end
end
```

The block runs once per key in that node, and every later pass gets the same
instance back. It doesn't run again, so change the Sigil afterwards through its
writers (or `rerenders_on`), not by editing the block: `Select#items=`,
`Table#rows=` and `ScrollView#rows=` swap in a new list and keep the cursor or
scroll position within it. Without a block, `sigil(key)` only looks the
instance up, so a handler can read
`sigil(:name).value` without keeping its own instance variable. A key that
hasn't been built yet raises `KeyError`. Keys are scoped to the
node that calls `sigil`: the same key in two Octagrams gives two instances.
So the node holding the keys must itself survive the pass: an Octagram built
inline in its parent's `partition` gets a fresh, empty set of keys each time;
key it too.
Regions shown at the same time need distinct keys: one instance can't fill two
regions, so placing it twice raises `Thaum::LayoutError`. A
key a pass leaves out keeps its instance, so `:name` above comes back with its
text when `editing` is true again. Call `forget(key)` and then `repartition`
to drop it and build a fresh one, for example to reset a form. Keys are never
pruned automatically, so per-record keys like `sigil([:row, id])` need a
`forget` when that record goes away. A class that defines its own `sigil`
method (an `attr_reader :sigil`, say) shadows the helper, so rename that
attribute.

