# frozen_string_literal: true

module Thaum
  class Panel
    # Dev-time check for Panel joins. A join needs both neighbors to opt in
    # (see Panel): when only one does, the shared edge is drawn twice
    # (┌──┐──┐) and nothing fails. After each partition the tree is walked
    # from the root and every one-sided join is logged through
    # Thaum.warn_internal, once per Panel and side, so a resize drag does
    # not repeat it.
    #
    # Adjacency is Panel#abutting: by rect, not by tree position, so Panels
    # in different plain Layouts still share a seam. A Panel without an App
    # (a Layout partitioned on its own) has no neighbors to ask about and is
    # skipped, as is a collapsed one, which draws nothing.
    module JoinCheck
      JOIN_WHERE = { left: "to its left", right: "to its right", top: "above it", bottom: "below it" }.freeze

      class << self
        def validate(root)
          panels = []
          Tree.walk(root) { |node| panels << node if node.is_a?(Panel) }
          panels.each do |panel|
            next if panel.thaum_app.nil? || collapsed?(panel.rect)

            panel.join.each { |side| check_panel_join(panel, side) }
          end
        end

        private

        def check_panel_join(panel, side)
          # A collapsed neighbor draws nothing, so it can't double the edge.
          abutting = panel.abutting(side).reject { |other| collapsed?(other.rect) }
          message  = one_sided_join_message(panel, side, abutting - panel.neighbors(side), abutting)
          return if message.nil? || !panel.first_join_warning?(side)

          Thaum.warn_internal(message, level: :warn)
        end

        def one_sided_join_message(panel, side, offenders, abutting)
          where = JOIN_WHERE.fetch(side)
          head  = "#{panel_label(panel)} has join: #{side.inspect}, but"
          tail  = "the shared edge is drawn twice"
          if abutting.empty?
            "#{head} no Panel is #{where} to join back"
          elsif offenders.any?
            names = offenders.map { |p| panel_name(p) }.join(", ")
            "#{head} the Panel #{where} (#{names}) has no join: #{Panel::OPPOSITE.fetch(side).inspect}; #{tail}"
          end
        end

        def collapsed?(rect) = rect.nil? || rect.width.zero? || rect.height.zero?

        # Panel "Files" in a sentence; an untitled Panel by its class. The
        # title is inspected: this can reach stderr, and a title may hold
        # control characters (Canvas sanitizes them only when drawing).
        def panel_label(panel) = titled?(panel) ? "Panel #{panel_name(panel)}" : panel_name(panel)
        def panel_name(panel) = titled?(panel) ? panel.title.to_s.inspect : panel.class.name
        def titled?(panel) = !panel.title.nil? && !panel.title.to_s.empty?
      end
    end
  end
end
