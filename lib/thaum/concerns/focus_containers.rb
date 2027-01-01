# frozen_string_literal: true

module Thaum
  module Concerns
    # Included by App, alongside Concerns::FocusHandoff, which calls
    # contain_focus at each point focus changes hands (ADR 0014).
    #
    # An Octagram contains focus while the focused Sigil is inside it. The
    # App keeps the Octagrams that do, and runs on_focus_enter and
    # on_focus_leave as that set changes. The set is kept rather than worked
    # out from the Sigil that had focus, because a repartition hands focus
    # over in two steps (a blur before the removed nodes unmount, a focus
    # after the new ones mount), and an Octagram that holds focus across
    # both, such as a Codex whose page turns, must run nothing.
    module FocusContainers
      # Framework-internal: the Octagrams that contain focus, innermost
      # first: each has heard on_focus_enter and not yet on_focus_leave.
      def thaum_focus_containers = @thaum_focus_containers || []

      private

      # Make `chain` (innermost first) the Octagrams that contain focus: the
      # ones that contained it and are not in `chain` hear on_focus_leave,
      # inner to outer, then the ones in `chain` that did not contain it
      # hear on_focus_enter, outer to inner. By identity. Defaults to the
      # Octagrams around the focused Sigil. No Octagram hears on_focus_enter
      # before its own on_mount: while the Sigil's on_focus waits for its
      # on_mount, the enters wait with it (thaum_focus_after_mount runs
      # them), and an Octagram waiting to mount, with those inside it, is
      # entered once it has (focus repair ends a repartition by calling this
      # again).
      #
      # The set changes one Octagram at a time, just before its hook runs,
      # so it always says which Octagrams heard enter and not leave. Outside
      # a focus change (a focus repair, a cover) a hook's focus runs at once,
      # as one from on_blur there does, and calls this again; once it has,
      # this call stops, since the chain it set out to reach is out of date.
      def contain_focus(chain = focus_containers(@focused_sigil))
        chain = enterable(chain)
        call = @thaum_contain_focus_calls = @thaum_contain_focus_calls.to_i + 1
        leaving  = thaum_focus_containers.reject { |octagram| holds?(chain, octagram) }
        entering = chain.reverse.reject { |octagram| holds?(thaum_focus_containers, octagram) }
        left_all = leaving.all? do |octagram|
          @thaum_focus_containers = thaum_focus_containers.reject { |o| o.equal?(octagram) }
          Thaum.safe_invoke("#{octagram.class}#on_focus_leave") { octagram.on_focus_leave }
          @thaum_contain_focus_calls == call
        end
        return unless left_all

        entering.each do |octagram|
          @thaum_focus_containers = [octagram, *thaum_focus_containers]
          Thaum.safe_invoke("#{octagram.class}#on_focus_enter") { octagram.on_focus_enter }
          break unless @thaum_contain_focus_calls == call
        end
      end

      # The Octagrams that contain focus while `sigil` holds it, innermost
      # first: every Octagram around it up to its layer root, and the root
      # too when it is an Overlay. The App is not an Octagram (ADR 0011).
      def focus_containers(sigil)
        root = sigil&.thaum_root or return []
        chain = enclosing_octagrams(sigil, root:)
        root.is_a?(Octagram) ? chain << root : chain
      end

      # `chain` less the Octagrams that can't hear on_focus_enter yet (see
      # contain_focus), keeping the ones that already contain focus.
      # Outermost first, so once one has to wait, the ones inside it do too.
      def enterable(chain)
        # nil.equal?(nil) is true, so check there is a Sigil waiting at all.
        waiting = !@focus_awaiting_mount.nil? && @focus_awaiting_mount.equal?(@focused_sigil)
        blocked = false
        chain.reverse.select do |octagram|
          next true if holds?(thaum_focus_containers, octagram)

          blocked ||= waiting || @awaiting_mount&.include?(octagram)
          !blocked
        end.reverse
      end

      def holds?(octagrams, octagram) = octagrams.any? { |o| o.equal?(octagram) }
    end
  end
end
