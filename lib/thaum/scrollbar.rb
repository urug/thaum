# frozen_string_literal: true

module Thaum
  # A proportional scrollbar: a track one cell thick with a thumb whose
  # length is the viewport's share of the content and whose place is the
  # offset's share of the scrollable range.
  class Scrollbar
    # start: first track cell of the thumb; length: cells it covers.
    Thumb = Data.define(:start, :length)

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

    def self.thumb_start(offset, max_offset, free)
      return 0 if offset.zero?
      return free if offset == max_offset

      start = (free * offset.to_f / max_offset).round
      free < 2 ? start : start.clamp(1, free - 1)
    end
    private_class_method :thumb_start
  end
end
