# frozen_string_literal: true

module Thaum
  class TextArea
    # Ctrl-_ undoes. Most terminals send the same byte for Ctrl-/ and
    # Ctrl-- (readline's undo keys), so those undo too. Ctrl-Z can't: Thaum
    # reserves it to suspend.
    DEFAULT_UNDO_KEYS = [KeyEvent.new(key: "_", ctrl: true)].freeze

    # Ctrl-Y redoes, as in most desktop editors, and so does Ctrl-Alt-_
    # (Emacs's undo-redo, C-M-_).
    DEFAULT_REDO_KEYS = [
      KeyEvent.new(key: "y", ctrl: true),
      KeyEvent.new(key: "_", ctrl: true, alt: true)
    ].freeze

    # Undo and redo over a History of the text's edits. Each restores the
    # cursor and selection the edit found or left, and scrolls back to the
    # cursor. Neither emits an event: an edit doesn't either.
    #
    # Reads and writes TextArea's @lines, @row, @col, @goal, @anchor and
    # @follow; @history is made in initialize and cleared by value=.
    module Undo
      # Takes back the last step: a run of typing or of deletes, a line
      # break, a paste, a cut or a replaced selection. Returns false, and
      # changes nothing, when there is nothing to undo.
      def undo = restore(@history.undo(@lines))

      # Does again the last step undone. Any new edit clears what there was
      # to redo. Returns false when there is nothing to redo.
      def redo = restore(@history.redo(@lines))

      def can_undo? = @history.can_undo?
      def can_redo? = @history.can_redo?

      private

      def undo_or_redo(event)
        key = event.to_h.slice(*SUBMIT_MATCH)
        if @undo_keys.include?(key) then undo
        elsif @redo_keys.include?(key) then self.redo
        else return false
        end
        true
      end

      # Replaces lines +rows+ with +new_lines+ and records the edit, with
      # the cursor and selection as they were before it and as it leaves
      # them, so undo and redo can put each back.
      def undoable(rows, new_lines, kind)
        before = [cursor, @anchor]
        old_lines = @lines[rows]
        @lines[rows] = new_lines
        yield
        @history.record(row: rows.begin, before: old_lines, after: new_lines, kind:,
                        state_before: before, state_after: [cursor, @anchor])
      end

      def restore(state)
        return false unless state

        (@row, @col), @anchor = state
        @goal = nil
        @follow = true
        lines_changed
        request_redraw
        true
      end
    end
  end
end
