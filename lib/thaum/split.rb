# frozen_string_literal: true

module Thaum
  # Sizing math for Layout#horizontal and #vertical: turns a parent Rect and
  # the region specs of one split into one child Rect per region.
  module Split
    module_function

    def rects(parent:, axis:, specs:)
      parent_rect = parent
      if axis == :cols
        total       = parent_rect.width
        fixed_total = specs.sum { |s| integer_size(val: s[:opts][:width], total: total) || 0 }
        fill_count  = specs.count { |s| s[:opts][:width] == :fill }
        fill_size   = fill_count.positive? ? (total - fixed_total) / fill_count : 0
        leftover    = fill_count.positive? ? (total - fixed_total) % fill_count : 0

        x = parent_rect.x
        specs.each_with_index.map do |spec, i|
          fill_index = specs[0..i].count { |s| s[:opts][:width] == :fill } - 1
          last_fill  = fill_index >= 0 && fill_index == fill_count - 1

          w = resolved_size(val: spec[:opts][:width], total: total, fill_size: fill_size,
                            extra: last_fill ? leftover : 0)
          w = apply_min_max(size: w, min: spec[:opts][:min], max: spec[:opts][:max])
          r = Rect.new(x: x, y: parent_rect.y, width: w, height: parent_rect.height)
          x += w
          r
        end
      else
        total       = parent_rect.height
        fixed_total = specs.sum { |s| integer_size(val: s[:opts][:height], total: total) || 0 }
        fill_count  = specs.count { |s| s[:opts][:height] == :fill }
        fill_size   = fill_count.positive? ? (total - fixed_total) / fill_count : 0
        leftover    = fill_count.positive? ? (total - fixed_total) % fill_count : 0

        y = parent_rect.y
        specs.each_with_index.map do |spec, i|
          fill_index = specs[0..i].count { |s| s[:opts][:height] == :fill } - 1
          last_fill  = fill_index >= 0 && fill_index == fill_count - 1

          h = resolved_size(val: spec[:opts][:height], total: total, fill_size: fill_size,
                            extra: last_fill ? leftover : 0)
          h = apply_min_max(size: h, min: spec[:opts][:min], max: spec[:opts][:max])
          r = Rect.new(x: parent_rect.x, y: y, width: parent_rect.width, height: h)
          y += h
          r
        end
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

    private_class_method :integer_size, :resolved_size, :apply_min_max
  end
end
