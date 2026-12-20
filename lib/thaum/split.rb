# frozen_string_literal: true

module Thaum
  # Sizing math for Layout#horizontal and #vertical: turns a parent Rect and
  # the region specs of one split into one child Rect per region.
  module Split
    module_function

    PADDING_SIDES = %i[top right bottom left].freeze
    # align: words for each axis, start first.
    ALIGN_WORDS = { cols: %i[left center right], rows: %i[top center bottom] }.freeze

    # One Rect per spec, laid along `axis` (:cols splits width, :rows
    # height). :fill regions share what fixed and percentage regions leave
    # (nothing, if they overflow the parent). A region with no size is sized
    # like a :fill but not counted as one. The remainder of the division goes
    # to the last :fill region and to every region after it that is sized
    # like a :fill.
    #
    # `gap` cells go between each pair of regions. They are taken out of
    # the parent before percentages and fills are resolved. When fixed
    # sizes (and min:) leave less room than the gaps want, every gap
    # shrinks to the same smaller size, down to 0, so a gap never pushes
    # a region further along than it would be without one.
    #
    # `align` places the regions along the axis when they and their gaps
    # leave part of it unused: :left, :center or :right for :cols, :top,
    # :center or :bottom for :rows. The default is the start (:left,
    # :top). Centering rounds toward the start. Regions that use the whole
    # axis, or overflow it, are not moved.
    def rects(parent:, axis:, specs:, gap: 0, align: nil)
      check_gap!(gap)
      key    = axis == :cols ? :width : :height
      total  = axis == :cols ? parent.width : parent.height
      sizes  = region_sizes(specs: specs, key: key, total: [total - (gap * gap_count(specs)), 0].max)
      gap    = fitted_gap(gap: gap, room: total - sizes.sum, count: gap_count(specs))
      unused = [total - sizes.sum - (gap * gap_count(specs)), 0].max
      offset = (axis == :cols ? parent.x : parent.y) + align_shift(axis: axis, align: align, unused: unused)

      sizes.map do |size|
        r = slice(parent: parent, axis: axis, offset: offset, size: size)
        offset += size + gap
        r
      end
    end

    # The part of `rect` inside `padding`: an Integer for every side, or a
    # Hash of :top, :right, :bottom and :left (a missing side is 0). When
    # the rect is too small for it, the padding is cut to fit, top before
    # bottom and left before right, so the result is never negative and
    # never leaves the rect.
    def pad(rect:, padding:)
      sides = padding_sides(padding)
      top    = [sides[:top], rect.height].min
      left   = [sides[:left], rect.width].min
      height = rect.height - top - [sides[:bottom], rect.height - top].min
      width  = rect.width - left - [sides[:right], rect.width - left].min
      Rect.new(x: rect.x + left, y: rect.y + top, width:, height:)
    end

    # Each region's length along the axis, out of `total`.
    def region_sizes(specs:, key:, total:)
      sizes = specs.map { |s| s[:opts][key] }
      fill_size, leftover = fill_shares(sizes: sizes, total: total)
      last_fill = sizes.rindex(:fill)

      specs.each_with_index.map do |spec, i|
        extra = last_fill && i >= last_fill ? leftover : 0
        size  = fixed_size(val: sizes[i], total: total) || (fill_size + extra)
        apply_min_max(size: size, min: spec[:opts][:min], max: spec[:opts][:max])
      end
    end

    def gap_count(specs) = [specs.size - 1, 0].max

    # The gap asked for, or as much of it as `room` holds for every gap.
    def fitted_gap(gap:, room:, count:)
      return 0 if count.zero?

      [gap, [room, 0].max / count].min
    end

    def padding_sides(padding)
      sides = padding.is_a?(Integer) ? PADDING_SIDES.to_h { |side| [side, padding] } : padding
      unless sides.is_a?(Hash) && (sides.keys - PADDING_SIDES).empty? &&
             sides.values.all? { |v| v.is_a?(Integer) && v >= 0 }
        raise LayoutError, "padding: must be a non-negative Integer or a Hash of " \
                           "top:, right:, bottom: and left:, got #{padding.inspect}"
      end

      PADDING_SIDES.to_h { |side| [side, sides.fetch(side, 0)] }
    end

    # How far `align` moves the regions along the axis, out of `unused`.
    def align_shift(axis:, align:, unused:)
      words = ALIGN_WORDS.fetch(axis)
      case words.index(align || words.first)
      when 0 then 0
      when 1 then unused / 2
      when 2 then unused
      else
        direction = axis == :cols ? "horizontal" : "vertical"
        raise LayoutError, "align: #{align.inspect} is not supported in #{direction}; " \
                           "use #{words[0].inspect}, #{words[1].inspect} or #{words[2].inspect}"
      end
    end

    def check_gap!(gap)
      return if gap.is_a?(Integer) && gap >= 0

      raise LayoutError, "gap: must be a non-negative Integer, got #{gap.inspect}"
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

    private_class_method :region_sizes, :gap_count, :fitted_gap, :check_gap!, :padding_sides, :align_shift,
                         :slice, :fill_shares, :fixed_size, :apply_min_max
  end
end
