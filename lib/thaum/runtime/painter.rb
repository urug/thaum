# frozen_string_literal: true

module Thaum
  module Runtime
    # Paints the App's tree, then each overlay bottom first, then the modal,
    # into a fresh Buffer and hands it to the Renderer. Called once per
    # dirty frame from the run loop.
    module Painter
      module_function

      def paint(app:, renderer:, cols:, rows:)
        theme  = app.theme
        buffer = Rendering::Buffer.new(width: cols, height: rows)
        paint_node(node: app, buffer: buffer, theme: theme)
        app.thaum_overlays.each { |overlay| paint_node(node: overlay, buffer: buffer, theme: theme) }
        paint_modal(app: app, buffer: buffer, theme: theme)
        renderer.render(buffer)
      end

      # Paint the modal Sigil into a Canvas built from its rect. The Buffer
      # silently drops out-of-bounds cells, so an overflowing or fully off-
      # screen modal clips naturally.
      def paint_modal(app:, buffer:, theme:)
        sigil = app.thaum_modal_sigil or return
        rect  = app.thaum_modal_rect  or return
        return if rect.width <= 0 || rect.height <= 0

        canvas = Rendering::Canvas.new(buffer: buffer, rect: rect)
        Thaum.safe_invoke("#{sigil.class}#render") { sigil.render(canvas: canvas, theme: theme) }
      end

      # Draw every Octagram background and leaf Sigil under node into its
      # own rect, in Tree.draw_walk order (later draws land on top). Nodes
      # without a rect are skipped.
      def paint_node(node:, buffer:, theme:)
        Tree.draw_walk(node) do |drawable|
          rect = drawable.rect or next
          canvas = Rendering::Canvas.new(buffer: buffer, rect: rect)
          Thaum.safe_invoke("#{drawable.class}#render") { drawable.render(canvas: canvas, theme: theme) }
        end
      end
    end
  end
end
