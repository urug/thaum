# frozen_string_literal: true

module Thaum
  # A proportional scrollbar: a track one cell thick with a thumb whose
  # length is the viewport's share of the content and whose place is the
  # offset's share of the scrollable range. There is no thumb while
  # everything fits.
  #
  # A scrollable Sigil owns one per axis and draws it inside its own rect
  # when the app asks for it (ScrollView.new(scrollbar: true)). Each frame
  # the Sigil hands it an Extent, which is all a bar needs to know:
  #
  #   @bar = Thaum::Scrollbar.new(axis: :vertical)
  #
  #   # in render, after drawing the content into a canvas one column narrower
  #   @bar.render(canvas: canvas, rect: bar_rect, theme: theme,
  #               extent: Thaum::Scrollbar::Extent.new(offset: @top, content: @lines.size,
  #                                                    viewport: canvas.height))
  #
  #   def on_mouse(event)
  #     return if @bar.on_mouse(event, extent: extent) { |offset| @top = offset }
  #     ...
  #   end
  #
  # A left press on the track pages one viewport toward the press; a left
  # press on the thumb grabs it, and its drags scroll in proportion, the
  # grabbed cell staying under the pointer. Pointer capture sends those
  # drags to the Sigil wherever the pointer goes, so the thumb keeps
  # tracking off the bar and pins at the ends. A press the bar takes keeps
  # its drags and release, so the Sigil never sees them.
  #
  # The track is drawn in theme.border and the thumb in theme.dim, with
  # distinct glyphs (│ or ─ and █), so the thumb reads without color too.
  class Scrollbar
    # Where the view is along one axis, in rows (or columns): offset is the
    # first one shown, content how many there are, viewport how many show.
    Extent = Data.define(:offset, :content, :viewport) do
      def max_offset = [content - viewport, 0].max
    end

    # start: first track cell of the thumb; length: cells it covers.
    Thumb = Data.define(:start, :length)

    AXES = %i[vertical horizontal].freeze
    TRACK = { vertical: "│", horizontal: "─" }.freeze
    THUMB = "█"
    OPTIONS = {
      false => [], nil => [], true => [:vertical], vertical: [:vertical], horizontal: [:horizontal], both: AXES
    }.freeze
    private_constant :OPTIONS

    # The thumb on a track +track+ cells long, for a view of +viewport+ rows
    # (or columns) at +offset+ into +content+ of them. nil when everything
    # fits, or there is no track to draw on.
    #
    # The thumb is at least one cell, and one cell short of the track
    # whenever anything is out of sight, so it always has room to move. It
    # is flush with an end only at that end's offset: rounding a view one
    # row from the top would otherwise draw it as at the top.
    def self.thumb(track:, offset:, content:, viewport:)
      return nil if track <= 0 || content <= viewport

      max_offset = content - [viewport, 0].max
      length = (track * viewport.to_f / content).round.clamp(1, [track - 1, 1].max)
      Thumb.new(start: thumb_start(offset.clamp(0, max_offset), max_offset, track - length), length: length)
    end

    # The offset that puts the thumb's first cell at +start+, the inverse of
    # thumb: what dragging the thumb there scrolls to.
    def self.offset_at(start:, track:, length:, max_offset:)
      free = track - length
      return 0 unless free.positive?

      (start.clamp(0, free) * max_offset.to_f / free).round
    end

    # One Scrollbar per axis a Sigil's scrollbar: option asks for, as
    # axis => Scrollbar: false or nil for none, true or :vertical,
    # :horizontal, or :both. +allowed+ is the axes that Sigil scrolls on;
    # +owner+ names it in the ArgumentError for anything else.
    def self.bars_for(option, owner:, allowed: AXES)
      axes = OPTIONS[option]
      unless axes && (axes - allowed).empty?
        choices = [false, true, *allowed, (:both if allowed == AXES)].compact
        raise ArgumentError, "#{owner} scrollbar: must be one of #{choices.map(&:inspect).join(', ')}, " \
                             "got #{option.inspect}"
      end

      axes.to_h { |axis| [axis, new(axis: axis)] }
    end

    # Splits +area+, a Rect, for bars on +axes+: a vertical bar takes its
    # last column and a horizontal bar its last row, each stopping short of
    # the corner they would share, which is left blank. Returns
    # [content Rect, { axis => bar Rect }], in +area+'s coordinates.
    def self.layout(area:, axes:)
      fitting = axes.select { |axis| (axis == :vertical ? area.width : area.height).positive? }
      content = fitting.reduce(area) { |rect, axis| shrink(rect, axis) }
      bars    = fitting.to_h { |axis| [axis, strip_beside(content, axis)] }
      [content, bars.reject { |_, rect| rect.width.zero? || rect.height.zero? }]
    end

    def self.shrink(rect, axis)
      axis == :vertical ? rect.with(width: rect.width - 1) : rect.with(height: rect.height - 1)
    end

    # The one-cell strip just past +content+'s right edge (vertical) or bottom edge.
    def self.strip_beside(content, axis)
      if axis == :vertical
        content.with(x: content.x + content.width, width: 1)
      else
        content.with(y: content.y + content.height, height: 1)
      end
    end
    private_class_method :shrink, :strip_beside

    # The part of +canvas+ left for content once +bars+ (from bars_for)
    # take their strips: +canvas+ itself when there are none.
    def self.content_canvas(canvas, bars)
      return canvas if bars.empty?

      canvas.sub(rect: layout(area: whole(canvas), axes: bars.keys).first)
    end

    # Draws each of +bars+ in its strip of +canvas+, with the Extent the
    # block returns for its axis. Call it after drawing the content, so the
    # extent has the offset that drawing settled on. +area+, a Rect local to
    # +canvas+, puts the bars beside part of it (Table's data rows) instead.
    def self.render_bars(bars, canvas:, theme:, area: whole(canvas))
      rects = layout(area: area, axes: bars.keys).last
      bars.each do |axis, bar|
        next bar.hide unless rects[axis]

        bar.render(canvas: canvas, rect: rects[axis], theme: theme, extent: yield(axis))
      end
    end

    def self.whole(canvas) = Rect.new(x: 0, y: 0, width: canvas.width, height: canvas.height)
    private_class_method :whole

    def self.thumb_start(offset, max_offset, free)
      return 0 if offset.zero?
      return free if offset == max_offset

      start = (free * offset.to_f / max_offset).round
      free < 2 ? start : start.clamp(1, free - 1)
    end
    private_class_method :thumb_start

    attr_reader :axis

    def initialize(axis:)
      unless AXES.include?(axis)
        raise ArgumentError, "Scrollbar axis: must be one of #{AXES.inspect}, got #{axis.inspect}"
      end

      @axis = axis
      @rect = nil # local to the owning Sigil, from the last render
      reset
    end

    # Draws the bar into +rect+, given in +canvas+'s coordinates, and
    # remembers it for on_mouse. +canvas+ is the owning Sigil's.
    def render(canvas:, rect:, theme:, extent:)
      @rect = rect
      strip = canvas.sub(rect: rect)
      strip.fill(char: TRACK.fetch(@axis), fg: theme.border, bg: theme.bg, highlight: false)
      thumb = thumb_for(extent) or return

      span = @axis == :vertical ? { y: thumb.start, height: thumb.length } : { x: thumb.start, width: thumb.length }
      strip.fill(char: THUMB, fg: theme.dim, **span)
    end

    # Offers a mouse event to the bar, with x/y relative to the owning
    # Sigil. Returns true if the bar took it, yielding the offset to scroll
    # to when the event moves the view; false leaves it to the Sigil.
    def on_mouse(event, extent:, &scroll)
      return press(event, extent, &scroll) if event.action == :press
      return false unless @held && %i[drag release].include?(event.action)

      if event.action == :release
        reset
      elsif @grab
        drag(event, extent, &scroll)
      end
      true
    end

    # Forgets where the bar was drawn, for a frame with no room for it, so
    # it takes no press there until it is drawn again.
    def hide
      @rect = nil
      reset
    end

    # Forgets a press or drag in progress: on release, and when the owning
    # Sigil resets its pointer state.
    def reset
      @grab = nil   # cells from the thumb's start to the pointer, while dragging it
      @held = false # a press the bar took, until its release
    end

    private

    def length_of(rect) = @axis == :vertical ? rect.height : rect.width

    def thumb_for(extent)
      return nil unless @rect

      Scrollbar.thumb(track: length_of(@rect), offset: extent.offset, content: extent.content,
                      viewport: extent.viewport)
    end

    # Position of the event along the track, from its first cell.
    def along(event) = @axis == :vertical ? event.y - @rect.y : event.x - @rect.x

    def on_bar?(event)
      event.button == :left && @rect && Runtime::HitTest.point_in_rect?(x: event.x, y: event.y, rect: @rect)
    end

    def press(event, extent)
      reset
      return false unless on_bar?(event)

      @held = true
      thumb = thumb_for(extent) or return true
      pos   = along(event)
      if pos < thumb.start then yield page(extent, -1)
      elsif pos >= thumb.start + thumb.length then yield page(extent, 1)
      else @grab = pos - thumb.start
      end
      true
    end

    def page(extent, direction)
      (extent.offset + (direction * extent.viewport)).clamp(0, extent.max_offset)
    end

    def drag(event, extent)
      thumb = thumb_for(extent) or return
      start = along(event) - @grab
      # Many offsets share a thumb position: scroll only when the thumb moves.
      return if start == thumb.start || thumb.length >= length_of(@rect)

      yield Scrollbar.offset_at(start: start, track: length_of(@rect), length: thumb.length,
                                max_offset: extent.max_offset)
    end
  end
end
