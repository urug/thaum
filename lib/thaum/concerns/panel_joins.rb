# frozen_string_literal: true

module Thaum
  module Concerns
    # Dev-time check for Panel joins. A join needs both neighbors to opt in
    # (see Panel): when only one does, the shared edge is drawn twice
    # (┌──┐──┐) and nothing fails. After each partition the tree is walked
    # from the root and every one-sided join is logged through
    # Thaum.warn_internal, once per Panel and side, so a resize drag does
    # not repeat it.
    #
    # Adjacency is by rect, not by tree position: Panels in different plain
    # Layouts still share a seam. Panel B is on the :right of A when B's
    # left column is the one after A's right column and their row ranges
    # overlap; the other sides mirror that. Whether joined Panels line up
    # as a grid is not checked here.
    module PanelJoins
      JOIN_OPPOSITE = { left: :right, right: :left, top: :bottom, bottom: :top }.freeze
      JOIN_WHERE = { left: "to its left", right: "to its right", top: "above it", bottom: "below it" }.freeze

      def validate_panel_joins_tree
        panels = []
        Tree.walk(self) { |node| panels << node if node.is_a?(Panel) }
        panels.each do |panel|
          next if collapsed?(panel.rect)

          panel.join.each { |side| check_panel_join(panel, side, panels) }
        end
      end

      private

      def check_panel_join(panel, side, panels)
        neighbors = panels.select { |other| !other.equal?(panel) && abuts?(panel.rect, other.rect, side) }
        back = JOIN_OPPOSITE.fetch(side)
        message = one_sided_join_message(panel, side, neighbors.reject { |n| n.join.include?(back) }, neighbors)
        return if message.nil? || warned_join?(panel, side)

        Thaum.warn_internal(message, level: :warn)
      end

      def one_sided_join_message(panel, side, offenders, neighbors)
        where = JOIN_WHERE.fetch(side)
        head  = "#{panel_label(panel)} has join: #{side.inspect}, but"
        tail  = "the shared edge is drawn twice"
        if neighbors.empty?
          "#{head} no Panel is #{where} to join back"
        elsif offenders.any?
          names = offenders.map { |p| panel_name(p) }.join(", ")
          "#{head} the Panel #{where} (#{names}) has no join: #{JOIN_OPPOSITE.fetch(side).inspect}; #{tail}"
        end
      end

      # Logs each (Panel, side) once for the Panel's lifetime. A WeakMap so
      # Panels dropped from the tree are not kept alive by it.
      def warned_join?(panel, side)
        @warned_panel_joins ||= ObjectSpace::WeakMap.new
        sides = (@warned_panel_joins[panel] ||= [])
        return true if sides.include?(side)

        sides << side
        false
      end

      def abuts?(rect, other, side)
        case side
        when :right  then other.x == rect.x + rect.width && overlap?(rect.y, rect.height, other.y, other.height)
        when :left   then other.x + other.width == rect.x && overlap?(rect.y, rect.height, other.y, other.height)
        when :bottom then other.y == rect.y + rect.height && overlap?(rect.x, rect.width, other.x, other.width)
        when :top    then other.y + other.height == rect.y && overlap?(rect.x, rect.width, other.x, other.width)
        end
      end

      def overlap?(start, length, other_start, other_length)
        start < other_start + other_length && other_start < start + length
      end

      def collapsed?(rect) = rect.nil? || rect.width.zero? || rect.height.zero?

      # Panel "Files" in a sentence; an untitled Panel by its class.
      def panel_label(panel) = titled?(panel) ? "Panel #{panel_name(panel)}" : panel_name(panel)
      def panel_name(panel) = titled?(panel) ? %("#{panel.title}") : panel.class.name
      def titled?(panel) = !panel.title.nil? && !panel.title.to_s.empty?
    end
  end
end
