# frozen_string_literal: true

module Thaum
  # Animated activity indicator. Advances one frame per `interval` seconds
  # via a scheduled `every` timer, so it is driven by tick deltas rather
  # than wall clock and works at whatever tick rate the app runs at.
  # Non-focusable.
  class Spinner
    include Sigil

    DEFAULT_FRAMES = %w[⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏].freeze

    rerenders_on :frame
    attr_reader :frames, :interval

    def initialize(frames: DEFAULT_FRAMES, interval: 0.1)
      @frames   = frames
      @interval = interval
      @frame    = 0
    end

    def focusable? = false

    # One row as wide as its widest frame. See region(width: :content).
    def content_size(**) = { width: @frames.map { |f| Rendering::TextLayout.width(f) }.max || 0, height: 1 }

    # Scheduled on mount so the timer's life matches the Sigil's place in
    # the tree. Fires at most once per tick, so a stalled Spinner resumes
    # from its current frame instead of fast-forwarding.
    def on_mount
      every(@interval) { self.frame = (frame + 1) % @frames.length }
    end

    def render(canvas:, theme:)
      canvas.fill(bg: theme.bg)
      canvas.text(content: @frames[@frame], fg: theme.accent, bg: theme.bg)
    end
  end
end
