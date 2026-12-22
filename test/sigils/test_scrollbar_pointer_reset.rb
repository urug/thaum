# frozen_string_literal: true

require "test_helper"

# A scrollable Sigil's reset_pointer_state (called on unmount) drops a thumb
# drag in progress, so a remounted Sigil doesn't scroll on a stray drag.
class TestScrollbarPointerReset < Minitest::Test
  LINES = (1..40).map { |n| "line #{n}" }.freeze

  SIGILS = {
    scroll_view: -> { Thaum::ScrollView.new(rows: LINES, scrollbar: true) },
    log_view: -> { Thaum::LogView.new(scrollbar: true).tap { |l| l.append(LINES) } },
    tree_view: -> { Thaum::TreeView.new(roots: Thaum::TreeView.from_hash(LINES), scrollbar: true) },
    table: -> { Thaum::Table.new(headers: %w[n], rows: LINES.map { |l| [l] }, scrollbar: true) }
  }.freeze

  def mouse(action, y) = Thaum::MouseEvent.new(button: :left, action: action, abs_x: 9, abs_y: y)

  # The thumb's first cell: the bottom of the track for a LogView, which
  # starts at the tail, and the top of the data rows for everything else.
  def thumb_y(name) = { log_view: 11, table: 2 }.fetch(name, 0)

  def draw(sigil)
    buffer = Thaum::Rendering::Buffer.new(width: 10, height: 12)
    sigil.render(canvas: Thaum::Rendering::Canvas.new(buffer: buffer, rect: Thaum::Rect.new(x: 0, y: 0, width: 10,
                                                                                            height: 12)),
                 theme: Thaum::Themes[:catppuccin_mocha])
    buffer.to_text_snapshot
  end

  SIGILS.each do |name, build|
    define_method(:"test_#{name}_drops_a_thumb_drag_on_reset") do
      sigil = build.call
      before = draw(sigil)
      sigil.on_mouse(mouse(:press, thumb_y(name)))
      sigil.reset_pointer_state
      sigil.on_mouse(mouse(:drag, name == :log_view ? -20 : 30))

      assert_equal before, draw(sigil)
    end

    define_method(:"test_#{name}_scrolls_on_a_thumb_drag_without_reset") do
      sigil = build.call
      before = draw(sigil)
      sigil.on_mouse(mouse(:press, thumb_y(name)))
      sigil.on_mouse(mouse(:drag, name == :log_view ? -20 : 30))

      refute_equal before, draw(sigil)
    end
  end
end
