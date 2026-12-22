# frozen_string_literal: true

module Thaum
  # One split of a partition, as Layout records it: `axis` is :rows for a
  # vertical split and :cols for a horizontal one, and `regions` holds one
  # Array per region, in order. A region's items are usually one Sigil or
  # Octagram, or a nested PartitionShape when the region laid out with
  # vertical/horizontal; a region that placed nothing is [].
  PartitionShape = Data.define(:axis, :regions)
end
