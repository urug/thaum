# frozen_string_literal: true

require "test_helper"
require "stringio"

# Widgets that show state through color must still show it once the
# terminal has reduced every color to its palette. Each case renders a
# widget in two states and compares what a terminal would show.
class TestLowColorState < Minitest::Test
  CAPABILITIES = %i[truecolor 256 ansi none].freeze

  def output(sigil, theme:, capability:, width: 6, height: 2)
    buf    = Thaum::Rendering::Buffer.new(width: width, height: height)
    canvas = Thaum::Rendering::Canvas.new(buffer: buf, rect: Thaum::Rect.new(x: 0, y: 0, width: width, height: height))
    canvas.fill(bg: theme.bg)
    sigil.render(canvas: canvas, theme: theme)
    out = StringIO.new
    Thaum::Rendering::Renderer.new(output: out, capability: capability).render(buf)
    screen(out.string)
  end

  # Each character the output draws, with the SGR attributes in force for it.
  # Escape sequences with no visible effect (a reset between two cells that
  # look alike) leave no trace, so only a visible difference tells two
  # outputs apart.
  def screen(output)
    attrs = []
    output.scan(/\e\[([\d;]*)m|\e\[[?\d;]*[A-Za-ln-z]|(.)/m).filter_map do |sgr, char|
      if sgr
        attrs = sgr.empty? || sgr == "0" ? [] : attrs + [sgr]
        nil
      elsif char
        [char, attrs.sort]
      end
    end
  end

  # Theme/capability pairs where the two states reach the terminal identically.
  def invisible(**size)
    CAPABILITIES.product(Thaum::Themes::BY_NAME.to_a).filter_map do |capability, (name, theme)|
      states = [yield(false), yield(true)].map { |sigil| output(sigil, theme: theme, capability: capability, **size) }
      "#{name}@#{capability}" if states.uniq.one?
    end
  end

  def test_select_cursor_row_is_visible
    assert_empty(invisible { |second| Thaum::Select.new(items: %w[x x], cursor: second ? 1 : 0) })
  end

  def test_tree_view_cursor_row_is_visible
    result = invisible do |second|
      tree = Thaum::TreeView.new(roots: Thaum::TreeView.from_hash("x" => nil, "y" => nil))
      tree.on_key(Thaum::KeyEvent.new(key: :down)) if second
      tree
    end
    assert_empty result
  end

  def test_table_selected_row_is_visible
    result = invisible(height: 4) do |second|
      table = Thaum::Table.new(headers: %w[h], rows: [%w[x], %w[x]], widths: [1])
      table.on_key(Thaum::KeyEvent.new(key: :down)) if second
      table
    end
    assert_empty result
  end

  def test_active_tab_is_visible
    assert_empty(invisible { |second| Thaum::Tabs.new(labels: %w[x x], active: second ? 1 : 0) })
  end

  def test_progress_is_visible
    assert_empty(invisible(height: 1) { |second| Thaum::ProgressBar.new(value: second ? 1.0 : 0.0) })
  end

  def test_indeterminate_progress_is_visible
    result = invisible(height: 1) do |second|
      bar = Thaum::ProgressBar.new(indeterminate: true)
      bar.on_tick(Thaum::TickEvent.new(time: 0.0, delta: 0.3)) if second
      bar
    end
    assert_empty result
  end

  def test_button_hover_is_visible
    result = invisible(height: 1) do |hovered|
      button = Thaum::Button.new(label: "x")
      button.on_mouse(Thaum::MouseEvent.new(action: :move, button: nil, abs_x: 0, abs_y: 0)) if hovered
      button
    end
    assert_empty result
  end

  def test_button_focus_is_visible
    assert_empty(invisible(height: 1) { |focused| focused_if(Thaum::Button.new(label: "x"), focused) })
  end

  def test_checkbox_focus_is_visible
    assert_empty(invisible(height: 1) { |focused| focused_if(Thaum::Checkbox.new(label: "x"), focused) })
  end

  private

  def focused_if(sigil, focused)
    sigil.define_singleton_method(:focused?) { focused }
    sigil
  end
end
