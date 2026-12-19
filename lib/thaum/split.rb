# frozen_string_literal: true

module Thaum
  # Sizing math for Layout#horizontal and #vertical: turns a parent Rect and
  # the region specs of one split into one child Rect per region.
  module Split
    module_function

    # One Rect per spec, laid along `axis` (:cols splits width, :rows
    # height). :fill regions share what fixed and percentage regions leave
    # (nothing, if they overflow the parent). A region with no size is sized
    # like a :fill but not counted as one. The remainder of the division goes
    # to the last :fill region and to every region after it that is sized
    # like a :fill.
    def rects(parent:, axis:, specs:)
      key    = axis == :cols ? :width : :height
      total  = axis == :cols ? parent.width : parent.height
      offset = axis == :cols ? parent.x : parent.y
      sizes  = specs.map { |s| s[:opts][key] }
      fill_size, leftover = fill_shares(sizes: sizes, total: total)
      last_fill = sizes.rindex(:fill)

      specs.each_with_index.map do |spec, i|
        extra = last_fill && i >= last_fill ? leftover : 0
        size  = fixed_size(val: sizes[i], total: total) || (fill_size + extra)
        size  = apply_min_max(size: size, min: spec[:opts][:min], max: spec[:opts][:max])
        r = slice(parent: parent, axis: axis, offset: offset, size: size)
        offset += size
        r
      end
    end

    # Each :fill's share and the remainder: what fixed and percentage regions
    # leave, never below 0, divided evenly among the :fill regions.
    def fill_shares(sizes:, total:)
      fills = sizes.count(:fill)
      return [0, 0] if fills.zero?

      fixed = sizes.sum { |val| fixed_size(val: val, total: total) || 0 }
      [total - fixed, 0].max.divmod(fills)
    end

    # The Rect at `offset` along `axis`, `size` long, spanning `parent` across it.
    def slice(parent:, axis:, offset:, size:)
      if axis == :cols
        Rect.new(x: offset, y: parent.y, width: size, height: parent.height)
      else
        Rect.new(x: parent.x, y: offset, width: parent.width, height: size)
      end
    end

    # An Integer as is, a "N%" String as N% of total (floored), and nil for
    # anything sized like a :fill: :fill itself, nil, or any other value.
    def fixed_size(val:, total:)
      return val                    if val.is_a?(Integer)
      return val.to_i * total / 100 if val.is_a?(String) && val.end_with?("%")

      nil
    end

    def apply_min_max(size:, min:, max:)
      size = [size, min].max if min
      size = [size, max].min if max
      [size, 0].max
    end

    private_class_method :slice, :fill_shares, :fixed_size, :apply_min_max
  end
end
