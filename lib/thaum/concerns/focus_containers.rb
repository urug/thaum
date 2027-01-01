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
      # Octagrams around the focused Sigil, less the ones it would enter
      # while its on_focus waits for its on_mount: on_focus_enter waits with
      # on_focus, so no Octagram hears it before its own on_mount.
      def contain_focus(chain = focus_containers(@focused_sigil))
        before = thaum_focus_containers
        # nil.equal?(nil) is true, so check there is a Sigil waiting at all.
        waiting = !@focus_awaiting_mount.nil? && @focus_awaiting_mount.equal?(@focused_sigil)
        chain = chain.select { |octagram| holds?(before, octagram) } if waiting
        @thaum_focus_containers = chain
        before.each do |octagram|
          next if holds?(chain, octagram)

          Thaum.safe_invoke("#{octagram.class}#on_focus_leave") { octagram.on_focus_leave }
        end
        chain.reverse_each do |octagram|
          next if holds?(before, octagram)

          Thaum.safe_invoke("#{octagram.class}#on_focus_enter") { octagram.on_focus_enter }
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

      def holds?(octagrams, octagram) = octagrams.any? { |o| o.equal?(octagram) }
    end
  end
end
