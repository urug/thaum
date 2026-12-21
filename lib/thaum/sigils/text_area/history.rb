# frozen_string_literal: true

module Thaum
  class TextArea
    # The undo and redo stacks of a TextArea. Pure: it knows lines only as
    # an Array of Strings, and a cursor state only as a value to hand back.
    #
    # Each step is a line-range diff: the lines from +row+ that read
    # +before+ came to read +after+. Undo splices +before+ back over
    # +after+ and returns the state before the edit; redo does the reverse
    # and returns the state after it.
    class History
      Step = Data.define(:row, :before, :after, :kind, :state_before, :state_after, :time)

      # Seconds between two edits of a run for the second to still join it.
      PAUSE = 1.0

      # Kinds of edit a run of which is one step. Any other kind (a paste,
      # a cut, a replaced selection, a line break) is a step of its own.
      COALESCING = %i[type backspace delete].freeze

      # Steps kept for undo, oldest dropped first; the same 100 as Codex's
      # page history.
      # A step holds only the lines it changed, so a long session costs at
      # most this many edits' worth of lines, however large the text.
      LIMIT = 100

      def initialize(clock:, pause: PAUSE, limit: LIMIT)
        @clock = clock
        @pause = pause
        @limit = limit
        @sealed = false
        @undo = []
        @redo = []
      end

      def can_undo? = !@undo.empty?
      def can_redo? = !@redo.empty?

      # Records that the lines from +row+ that read +before+ now read
      # +after+. A new edit leaves nothing to redo.
      def record(row:, before:, after:, kind:, state_before:, state_after:)
        @redo.clear
        step = Step.new(row:, before: before.dup.freeze, after: after.dup.freeze, kind:,
                        state_before:, state_after:, time: @clock.call)
        joins?(step) ? @undo[-1] = merge(@undo.last, step) : @undo << step
        @undo.shift while @undo.length > @limit
        @sealed = false
      end

      # Forgets every step, as when the text is replaced outright.
      def clear
        @undo.clear
        @redo.clear
        seal
      end

      # Ends the current run, so the next edit is a step of its own.
      def seal = @sealed = true

      # Puts the last step's lines back into +lines+ and returns the state
      # before it, or nil when there is nothing to undo.
      def undo(lines)
        step = @undo.pop or return
        lines[step.row, step.after.length] = step.before
        @redo << step
        seal
        step.state_before
      end

      def redo(lines)
        step = @redo.pop or return
        lines[step.row, step.before.length] = step.after
        @undo << step
        seal
        step.state_after
      end

      private

      # A step joins the last one when both are of the same coalescing
      # kind, it starts where the last one left the cursor, follows it
      # within the pause, and its lines overlap or touch the last one's.
      def joins?(step)
        last = @undo.last
        return false if @sealed || last.nil? || !COALESCING.include?(step.kind) || step.kind != last.kind

        step.state_before == last.state_after && step.time - last.time <= @pause &&
          step.row <= last.row + last.after.length && step.row + step.before.length >= last.row
      end

      # One step that does +first+ then +second+. It spans both line
      # ranges: the lines of +second+'s before that lie outside +first+'s
      # after were untouched by +first+, so they stand on either side of
      # +first+'s before, and +second+ applies within +first+'s after.
      def merge(first, second)
        top = [first.row, second.row].min
        head = second.before.take(first.row - top)
        tail = second.before.drop(first.row + first.after.length - second.row)
        middle = head + first.after + tail
        middle[second.row - top, second.before.length] = second.after
        first.with(row: top, before: (head + first.before + tail).freeze, after: middle.freeze,
                   state_after: second.state_after, time: second.time)
      end
    end
  end
end
