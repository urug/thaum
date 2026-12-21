# frozen_string_literal: true

module Thaum
  module Concerns
    # Included by App.
    module TabNavigation
      # Called by the framework before the App's key_mapping or on_key sees a
      # bubbled :tab. Shift-Tab moves focus backward; plain Tab moves forward.
      # The App's handler then runs with focus already updated (see spec — Tab pipeline).
      #
      # Cycling is SCOPED: it steps through the focusable units of the
      # focused Sigil's innermost Octagram (or of the keyboard root, for a
      # Sigil in no Octagram). Reaching the boundary bubbles to the parent
      # scope, which treats the inner Octagram as a single unit. Every Sigil
      # takes this one path, so Tab from outside an Octagram agrees with Tab
      # from inside it; with no Octagram in the tree it visits the same
      # Sigils focus_next does. With nothing focused, Tab focuses the first
      # Sigil in focus_next order (Shift-Tab, the last).
      def thaum_handle_tab_cycle(event)
        direction = event.shift? ? :prev : :next
        sigil = @focused_sigil
        return direction == :next ? focus_next : focus_prev unless sigil

        target = scoped_tab_target(sigil:, direction:)
        focus(target) if target
      end

      private

      # Walk scopes from innermost outward. At each scope, find the unit
      # representing where we currently are (the sigil itself, or the inner
      # Octagram unit we just bubbled out of). Step one unit in `direction`.
      # If stepping would wrap past the scope boundary, or the scope has no
      # focusable unit left, bubble to the parent scope. The root of the
      # layer holding the keyboard (the App, or an overlay) wraps within
      # itself and is never left. Units follow that root's
      # thaum_effective_focus_order, so Tab agrees with focus_next.
      def scoped_tab_target(sigil:, direction:)
        root         = thaum_keyboard_root
        order        = root.thaum_effective_focus_order
        scope        = innermost_octagram_for(sigil) || root
        current_unit = sigil

        loop do
          units = scope.thaum_focus_scope_units(order: order)
          unit  = next_unit(units:, current_unit:, direction:, wrap: scope.equal?(root))
          return resolve_unit(unit:, direction:, order:) if unit
          return nil if scope.equal?(root)

          # Bubble to parent scope; the Octagram itself becomes the unit.
          current_unit = scope
          scope        = innermost_octagram_for(scope) || root
        end
      end

      # The unit after (or before) current_unit, or nil past the scope's
      # boundary unless `wrap`. A current_unit that isn't in `units` (it
      # stopped being focusable, or is an Octagram with nothing focusable
      # left) enters the scope at its first unit for Tab and its last for
      # Shift-Tab. nil when the scope has no units.
      def next_unit(units:, current_unit:, direction:, wrap:)
        edge = direction == :next ? units.first : units.last
        idx  = units.index(current_unit)
        return edge if idx.nil?

        new_idx = idx + (direction == :next ? 1 : -1)
        return units[new_idx] if new_idx.between?(0, units.size - 1)

        edge if wrap
      end

      # Drill into a unit to get the focusable Sigil to focus. Plain Sigil →
      # itself. Octagram → its first (or last) unit in `order`, drilled into
      # the same way, so entering an Octagram agrees with stepping through
      # its units, and with focus_next, since every focus_order keeps a
      # nested Octagram's leaves in one run (ADR 0002).
      def resolve_unit(unit:, direction:, order:)
        return unit if unit.is_a?(Sigil)
        return nil  unless unit.respond_to?(:thaum_focus_scope_units)

        units = unit.thaum_focus_scope_units(order:)
        edge  = direction == :next ? units.first : units.last
        edge && resolve_unit(unit: edge, direction:, order:)
      end

      # Innermost enclosing Octagram in the handler chain, or nil if none
      # (focused sigil is directly under App with no Octagram between).
      def innermost_octagram_for(node)
        parent = node.thaum_handler_parent
        while parent
          return parent if parent.is_a?(Octagram)

          parent = parent.respond_to?(:thaum_handler_parent) ? parent.thaum_handler_parent : nil
        end
        nil
      end
    end
  end
end
