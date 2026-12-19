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
      key         = axis == :cols ? :width : :height
      total       = axis == :cols ? parent.width : parent.height
      fixed_total = specs.sum { |s| integer_size(val: s[:opts][key], total: total) || 0 }
      fill_count  = specs.count { |s| s[:opts][key] == :fill }
      available   = [total - fixed_total, 0].max
      fill_size   = fill_count.positive? ? available / fill_count : 0
      leftover    = fill_count.positive? ? available % fill_count : 0

      offset = axis == :cols ? parent.x : parent.y
      specs.each_with_index.map do |spec, i|
        fill_index = specs[0..i].count { |s| s[:opts][key] == :fill } - 1
        last_fill  = fill_index >= 0 && fill_index == fill_count - 1

        size = resolved_size(val: spec[:opts][key], total: total, fill_size: fill_size,
                             extra: last_fill ? leftover : 0)
        size = apply_min_max(size: size, min: spec[:opts][:min], max: spec[:opts][:max])
        r = slice(parent: parent, axis: axis, offset: offset, size: size)
        offset += size
        r
      end
    end

    # The Rect at `offset` along `axis`, `size` long, spanning `parent` across it.
    def slice(parent:, axis:, offset:, size:)
      if axis == :cols
        Rect.new(x: offset, y: parent.y, width: size, height: parent.height)
      else
        Rect.new(x: parent.x, y: offset, width: parent.width, height: size)
      end
    end

    def integer_size(val:, total:)
      return val             if val.is_a?(Integer)
      return nil             if val == :fill
      return val.to_i * total / 100 if val.is_a?(String) && val.end_with?("%")

      nil
    end

    def resolved_size(val:, total:, fill_size:, extra:)
      return val                    if val.is_a?(Integer)
      return fill_size + extra      if val == :fill
      return val.to_i * total / 100 if val.is_a?(String) && val.end_with?("%")

      fill_size + extra # default to fill if unspecified
    end

    def apply_min_max(size:, min:, max:)
      size = [size, min].max if min
      size = [size, max].min if max
      [size, 0].max
    end

    private_class_method :slice, :integer_size, :resolved_size, :apply_min_max
  end
end
