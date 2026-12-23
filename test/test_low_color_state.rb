# frozen_string_literal: true

require "test_helper"
require "stringio"
require "thaum/test"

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
    CAPABILITIES.product(Thaum::Themes.to_h.to_a).filter_map do |capability, (name, theme)|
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

  # The label covers the whole bar, so at none only reverse video on its
  # cells shows how far the bar has filled.
  def test_progress_under_a_label_is_visible
    result = invisible(width: 4, height: 1) { |full| Thaum::ProgressBar.new(value: full ? 1.0 : 0.0, label: "abcd") }
    assert_empty result
  end

  # Each label glyph, on the fill and off it, is drawn in a color other
  # than the one behind it, after reverse video swaps them. At 16 colors
  # that swap shows a glyph on the fill light on dark, like one off it:
  # readable, but the fill doesn't show behind it.
  def test_progress_label_is_readable
    result = CAPABILITIES.product(Thaum::Themes.to_h.to_a).filter_map do |capability, (name, theme)|
      bar   = Thaum::ProgressBar.new(value: 0.5, label: "abcd")
      cells = output(bar, theme: theme, capability: capability, width: 8, height: 1).reject { |cell| cell.first == " " }
      "#{name}@#{capability}" unless cells.size == 4 && cells.all? { |_, attrs| readable?(attrs) }
    end
    assert_empty result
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

  def test_checkbox_switch_state_is_visible
    assert_empty(invisible(height: 1) { |on| Thaum::Checkbox.new(checked: on, style: :switch) })
  end

  def test_checkbox_switch_focus_is_visible
    result = invisible(width: 12, height: 1) do |focused|
      focused_if(Thaum::Checkbox.new(label: "x", style: :switch), focused)
    end
    assert_empty result
  end

  def test_text_area_selection_is_visible
    result = invisible do |selected|
      area = Thaum::TextArea.new(value: "xx")
      area.on_key(Thaum::KeyEvent.new(key: :left, shift: true)) if selected
      area
    end
    assert_empty result
  end

  def test_text_area_selection_is_visible_across_wrapped_rows
    result = invisible do |selected|
      area = Thaum::TextArea.new(value: "xxxxxxxx", wrap: :char)
      area.on_key(Thaum::KeyEvent.new(key: :home, ctrl: true, shift: true)) if selected
      area
    end
    assert_empty result
  end

  # The seam belongs to the Panel that doesn't have focus, so it is lit
  # only by its neighbor's focus. Compares the seam cells alone, with the
  # focused Panel on the far side of the seam vs. focus outside both.
  def test_panel_seam_focus_is_visible
    { vertical: [3, 0..2].then { |x, ys| ys.map { |y| [x, y] } },
      horizontal: (0..6).map { |x| [x, 2] } }.each do |direction, cells|
      result = CAPABILITIES.product(Thaum::Themes.to_h.to_a).filter_map do |capability, (name, theme)|
        states = [false, true].map do |focused|
          seam_output(direction, focused: focused, cells: cells, theme: theme, capability: capability)
        end
        "#{name}@#{capability}" if states.uniq.one?
      end
      assert_empty result, "#{direction} seam"
    end
  end

  # The helper the label checks lean on: reverse video swaps the colors
  # but can't make two equal ones differ.
  def test_readable_sees_equal_colors_under_reverse_video
    refute readable?(%w[7 30 40])
    assert readable?(%w[7 30 47])
  end

  private

  # Whether a glyph drawn with these SGR attributes shows in a color other
  # than its background's. With no colors (capability none) it always does.
  def readable?(attrs)
    fg = attrs.find { |sgr| sgr.match?(/\A(3[0-7]|9[0-7]|38;)/) }
    bg = attrs.find { |sgr| sgr.match?(/\A(4[0-7]|10[0-7]|48;)/) }
    return true if fg.nil? && bg.nil?

    # Reverse video (7) swaps the two, which can't make equal colors differ.
    fg.to_s.sub(/\A(3|9|38)/, "") != bg.to_s.sub(/\A(4|10|48)/, "")
  end

  # Two joined Panels plus a Checkbox outside them. The far-side Panel
  # (the right one, or the upper one) holds the other Checkbox; focus
  # starts there and moves outside with Tab when not focused.
  def seam_output(direction, focused:, cells:, theme:, capability:)
    inside   = Thaum::Checkbox.new(label: "x")
    outside  = Thaum::Checkbox.new(label: "y")
    app      = seam_app(direction, inside, outside)
    app.define_singleton_method(:on_mount) { decree(thaum: { theme: }) }
    Thaum::Test::Harness.run(app, cols: 7, rows: 6) do |h|
      h.key(:tab) unless focused
      seam = Thaum::Rendering::Buffer.new(width: cells.size, height: 1)
      cells.each_with_index do |(x, y), i|
        cell = h.buffer.cell(x: x, y: y)
        seam.set(x: i, y: 0, char: cell.char, style: cell.style)
      end
      out = StringIO.new
      Thaum::Rendering::Renderer.new(output: out, capability: capability).render(seam)
      screen(out.string)
    end
  end

  def seam_app(direction, inside, outside)
    Class.new do
      include Thaum::App

      define_method(:partition) do
        vertical do
          region(height: 5) do
            if direction == :vertical
              horizontal do
                region(width: 4)     { Thaum::Panel.new(child: Thaum::Text.new(content: ""), join: :right) }
                region(width: :fill) { Thaum::Panel.new(child: inside, join: :left) }
              end
            else
              vertical do
                region(height: 2)     { Thaum::Panel.new(child: inside, join: :bottom) }
                region(height: :fill) { Thaum::Panel.new(child: Thaum::Text.new(content: ""), join: :top) }
              end
            end
          end
          region(height: :fill) { outside }
        end
      end
    end.new
  end

  def focused_if(sigil, focused)
    sigil.define_singleton_method(:focused?) { focused }
    sigil
  end
end
