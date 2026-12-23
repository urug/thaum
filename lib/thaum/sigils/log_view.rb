# frozen_string_literal: true

module Thaum
  # An append-only line buffer that follows the tail, for logs and command
  # output.
  #
  #   log = Thaum::LogView.new(max_lines: 5_000)
  #   log.append("started")
  #   log.append(["two", "lines"])
  #   log.append("disk full", style: :error_fg)          # a theme token
  #   log.append([["WARN ", warn_style], ["slow", plain]]) # styled runs
  #   log.append([["WARN ", :warning_fg], ["slow", nil]])   # token and nil runs
  #
  # It follows the tail by default. Scrolling up (arrows, PgUp, Home, wheel)
  # stops following; scrolling back to the bottom, or End, resumes it. Once
  # more than max_lines are held the oldest are dropped, and a scrolled view
  # stays on the lines it was showing.
  #
  # append requests its own render, so call it from a timer, on_tick, or the
  # on_event handler that receives an Action's result. It is not thread-safe:
  # don't call it from inside an Action's background method.
  #
  # Stands alone rather than extending ScrollView: ScrollView scrolls a fixed
  # Array by an absolute offset, while here the offset follows from whether
  # the view is following, and lines carry styles. Lines wider than the view
  # are clipped; there is no horizontal scrolling.
  #
  # scrollbar: true draws a vertical Scrollbar in the last column (see
  # ScrollView). Moving the thumb off the bottom pauses following, and
  # back to the bottom resumes it.
  class LogView
    include Sigil

    WHEEL_STEP = ScrollView::WHEEL_STEP
    DEFAULT_MAX_LINES = 10_000

    # content is a String or an Array of [String, style] runs, where a run's
    # style is nil, a Rendering::Style or a Theme token. style is nil,
    # a Rendering::Style, or a Theme token (:error_fg) used as the fg. A
    # Style's own colors are raw, so a Symbol in one is an ANSI name.
    Line = Data.define(:content, :style)

    attr_reader :max_lines

    def initialize(max_lines: DEFAULT_MAX_LINES, scrollbar: false)
      unless max_lines.is_a?(Integer) && max_lines.positive?
        raise ArgumentError, "max_lines must be a positive Integer, got #{max_lines.inspect}"
      end

      @max_lines = max_lines
      @lines     = []
      @follow    = true
      @top       = 0 # first visible line while not following
      @bars      = Scrollbar.bars_for(scrollbar, owner: "LogView", allowed: [:vertical])
    end

    # Line records are frozen, and so is their content.
    def lines  = @lines.dup
    def size   = @lines.size
    def follow? = @follow

    # Appends a String (split on line breaks), an Array of Strings, one line
    # of styled runs ([[String, style], ...], each style nil, a Style or a
    # Theme token), or an Array of such lines. Raises ArgumentError for an
    # Array that mixes runs with other lines or has a run style of another
    # kind.
    # style: applies to String lines: a Rendering::Style, or a Theme color
    # name such as :error_fg.
    def append(line_or_lines, style: nil)
      check_style(style)
      added = to_lines(line_or_lines, style)
      return if added.empty?

      @lines.concat(added)
      evict
      request_render
    end

    def clear
      @lines.clear
      @follow = true
      @top    = 0
      request_render
    end

    def scroll_to_end
      @follow = true
      request_render
    end

    def scroll_to_top
      scroll_to(0)
    end

    def on_key(event)
      case event.key
      when :up        then edge?(event, first_visible.zero?) ? emit(event) : scroll_by(-1)
      when :down      then edge?(event, first_visible >= max_top) ? emit(event) : scroll_by(1)
      when :page_up   then scroll_by(-page)
      when :page_down then scroll_by(page)
      when :home      then scroll_to_top
      when :end       then scroll_to_end
      else                 emit event
      end
    end

    def on_mouse(event)
      return if @bars.any? { |_, bar| bar.on_mouse(event, extent: extent) { |top| scroll_to(top) } }

      case event.button
      when :wheel_up   then scroll_by(-WHEEL_STEP)
      when :wheel_down then scroll_by(WHEEL_STEP)
      else                  emit event
      end
    end

    def reset_pointer_state = @bars.each_value(&:reset)

    def render(canvas:, theme:)
      full   = canvas
      canvas = Scrollbar.content_canvas(full, @bars)
      @viewport_height = canvas.height
      canvas.fill(bg: theme.bg)
      top = first_visible
      @top = top unless @follow # a resize can move it; eviction shifts from what is shown

      @lines[top, canvas.height].to_a.each_with_index do |line, y|
        draw_line(canvas: canvas, line: line, y: y, theme: theme)
      end

      draw_paused_marker(canvas: canvas, theme: theme, below: @lines.size - top - canvas.height)
      Scrollbar.render_bars(@bars, canvas: full, theme: theme) { extent }
    end

    private

    # An unmodified arrow with nowhere further to scroll is passed on.
    def edge?(event, at_edge) = at_edge && !(event.ctrl? || event.alt? || event.shift?)

    def viewport_height = @viewport_height || rect&.height || 0
    def page            = [viewport_height, 1].max
    def max_top         = [@lines.size - viewport_height, 0].max
    def first_visible   = @follow ? max_top : @top.clamp(0, max_top)
    def extent = Scrollbar::Extent.new(offset: first_visible, content: @lines.size, viewport: viewport_height)

    def scroll_by(delta)
      scroll_to(first_visible + delta)
    end

    def scroll_to(top)
      @top    = top.clamp(0, max_top)
      @follow = @top >= max_top
      request_render
    end

    def evict
      excess = @lines.size - @max_lines
      return unless excess.positive?

      @lines.shift(excess)
      @top = [@top - excess, 0].max
    end

    def check_style(style)
      return if style.nil? || style.is_a?(Rendering::Style) || Theme.token?(style)

      raise ArgumentError,
            "LogView style: must be a Rendering::Style or a Theme token (#{Theme.tokens.join(', ')}), " \
            "got #{style.inspect}"
    end

    def to_lines(input, style)
      case input
      when Array
        return [Line.new(content: own_runs(input), style: nil)] if runs?(input)

        check_not_runs(input)
        input.flat_map { |item| to_lines(item, style) }
      else
        text_lines(input.to_s).map { |text| Line.new(content: text, style: style) }
      end
    end

    # An empty String is one blank line, not none.
    def text_lines(text)
      return [""] if text.empty?

      text.each_line(chomp: true).map(&:freeze)
    end

    # Frozen copies, so neither the caller nor a reader of #lines can rewrite
    # a buffered line.
    def own_runs(runs)
      runs.map { |str, style| [str.to_s.dup.freeze, style].freeze }.freeze
    end

    # One line of styled runs: [[String, style], ...], where every style is
    # nil, a Rendering::Style or a Theme token.
    def runs?(array)
      !array.empty? && array.all? { |item| run?(item) && run_style?(item[1]) }
    end

    # Shaped like a run: [String, x] where x isn't text. ["a", "b"] is two lines.
    def run?(item)
      item.is_a?(Array) && item.size == 2 && item[0].is_a?(String) && !item[1].is_a?(String)
    end

    # A Style or token is never line text, so one in a list of lines, or in
    # an Array inside it, marks runs that went wrong.
    def meant_as_run?(item)
      return run_marker?(item) unless item.is_a?(Array)

      (run?(item) && !item[1].nil?) || item.any? { |part| run_marker?(part) }
    end

    def run_marker?(value) = value.is_a?(Rendering::Style) || Theme.token?(value)

    def run_style?(style) = style.nil? || style.is_a?(Rendering::Style) || Theme.token?(style)

    # Raises rather than splitting broken runs into lines of garbage.
    def check_not_runs(array)
      bad = array.find { |item| meant_as_run?(item) }
      return unless bad

      if run?(bad) && !run_style?(bad[1])
        raise ArgumentError,
              "LogView run style: must be nil, a Rendering::Style or a Theme token " \
              "(#{Theme.tokens.join(', ')}), got #{bad[1].inspect}"
      end

      raise ArgumentError, "LogView append: a line of runs must hold only [String, style] runs, got #{array.inspect}"
    end

    def draw_line(canvas:, line:, y:, theme:)
      content = line.content
      if content.is_a?(Array)
        canvas.text(content: content.map { |str, style| [str, themed(run_style(style, theme), theme)] }, y: y)
      else
        case (style = line.style)
        when Symbol then canvas.text(content: content, y: y, fg: theme.resolve(style))
        when nil    then canvas.text(content: content, y: y, fg: theme.fg)
        else             canvas.text(content: [[content, themed(style, theme)]], y: y)
        end
      end
    end

    # A token run style is resolved at draw time, so it follows theme changes.
    def run_style(style, theme)
      style.is_a?(Symbol) ? Rendering::Style.new(fg: theme.resolve(style)) : style
    end

    # Styled runs bypass Canvas's blending, so fill in the colors a Style
    # leaves unset with the theme's, rather than the terminal default.
    def themed(style, theme)
      style ||= Rendering::Style.new
      style.with(fg: style.fg || theme.fg, bg: style.bg || theme.bg)
    end

    # Shown while paused with lines below the view. Highlighted so it stays
    # visible at 16 colors and without color.
    def draw_paused_marker(canvas:, theme:, below:)
      return if @follow || !below.positive? || canvas.width.zero? || canvas.height.zero?

      canvas.text(content: " ▼ #{below} more ", y: canvas.height - 1, align: :right,
                  fg: theme.selection_fg, bg: theme.selection, highlight: true)
    end
  end
end
