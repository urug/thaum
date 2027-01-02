# frozen_string_literal: true

module Thaum
  module Runtime
    # Paints the App's tree, then each overlay bottom first, into a fresh
    # Buffer and hands it to the Renderer. Called once per
    # dirty frame from the run loop.
    module Painter
      module_function

      def paint(app:, renderer:, cols:, rows:)
        theme  = app.theme
        buffer = Rendering::Buffer.new(width: cols, height: rows)
        # A render may record what it drew, but its emit, summon, after /
        # every and request_redraw do nothing while the App is painting.
        app.thaum_painting do
          paint_node(node: app, buffer: buffer, theme: theme)
          app.thaum_overlays.each do |overlay|
            # An overlay dims what is below it before it draws.
            overlay.thaum_dim_rects.each { |rect| buffer.restyle(rect) { |style| style.with(dim: true) } }
            paint_node(node: overlay, buffer: buffer, theme: theme)
          end
        end
        renderer.present(buffer)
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
