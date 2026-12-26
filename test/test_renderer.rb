# frozen_string_literal: true

require "test_helper"

class TestRenderer < Minitest::Test
  def setup
    @output = StringIO.new
    @renderer = Thaum::Rendering::Renderer.new(output: @output)
  end

  def buf(width:, height:)
    Thaum::Rendering::Buffer.new(width: width, height: height)
  end

  def canvas(buffer)
    Thaum::Rendering::Canvas.new(buffer: buffer,
                                 rect: Thaum::Rect.new(x: 0, y: 0, width: buffer.width, height: buffer.height))
  end

  # --- Cursor ---

  def test_hides_cursor_when_buffer_cursor_is_nil
    b = buf(width: 5, height: 1)
    canvas(b).text(content: "hello")
    @renderer.present(b)
    assert_includes @output.string, Thaum::Seq::CURSOR_HIDE
  end

  def test_positions_and_shows_cursor_when_set
    b = buf(width: 5, height: 1)
    canvas(b).text(content: "hello")
    b.cursor = [2, 0]
    @renderer.present(b)
    assert_includes @output.string, Thaum::Seq.cursor_pos(x: 3, y: 1)
    assert_includes @output.string, Thaum::Seq::CURSOR_SHOW
  end

  def test_cursor_change_redraws_even_when_cells_unchanged
    b1 = buf(width: 5, height: 1)
    canvas(b1).text(content: "hello")
    b1.cursor = [1, 0]
    @renderer.present(b1)
    @output.truncate(0)
    @output.rewind

    b2 = buf(width: 5, height: 1)
    canvas(b2).text(content: "hello")
    b2.cursor = [3, 0]
    @renderer.present(b2)
    assert_includes @output.string, Thaum::Seq.cursor_pos(x: 4, y: 1)
  end

  # Writing a dirty span leaves the terminal cursor at its end, so a shown
  # cursor has to be put back even when its position didn't change.
  def test_cell_change_puts_an_unchanged_cursor_back
    b1 = buf(width: 10, height: 2)
    b1.cursor = [2, 0]
    @renderer.present(b1)
    @output.truncate(0)
    @output.rewind

    b2 = buf(width: 10, height: 2)
    b2.cursor = [2, 0]
    canvas(b2).text(content: "X", x: 7, y: 1)
    @renderer.present(b2)
    assert_equal "#{Thaum::Seq::SYNC_BEGIN}\e[2;8HX\e[0m" \
                 "#{Thaum::Seq.cursor_pos(x: 3, y: 1)}#{Thaum::Seq::CURSOR_SHOW}#{Thaum::Seq::SYNC_END}",
                 @output.string
  end

  def test_unchanged_frame_writes_nothing
    b1 = buf(width: 5, height: 1)
    b1.cursor = [2, 0]
    @renderer.present(b1)
    @output.truncate(0)
    @output.rewind

    b2 = buf(width: 5, height: 1)
    b2.cursor = [2, 0]
    @renderer.present(b2)
    assert_equal "", @output.string
  end

  # --- Character output ---

  def test_presents_characters
    b = buf(width: 5, height: 1)
    canvas(b).text(content: "Hello")
    @renderer.present(b)
    assert_includes @output.string, "Hello"
  end

  def test_blank_buffer_presents_spaces
    b = buf(width: 3, height: 1)
    @renderer.present(b)
    assert_includes @output.string, "   "
  end

  # --- Cursor positioning ---

  def test_positions_first_row_at_top_left
    b = buf(width: 5, height: 1)
    @renderer.present(b)
    assert_includes @output.string, "\e[1;1H"
  end

  def test_positions_second_row_correctly
    b = buf(width: 3, height: 2)
    @renderer.present(b)
    assert_includes @output.string, "\e[2;1H"
  end

  def test_row_order_in_output
    b = buf(width: 3, height: 2)
    canvas(b).text(content: "ABC", y: 0)
    canvas(b).text(content: "XYZ", y: 1)
    @renderer.present(b)
    out = @output.string
    assert out.index("ABC") < out.index("XYZ"), "row 0 must appear before row 1"
  end

  # --- Style: text attributes ---

  def test_bold
    b = buf(width: 1, height: 1)
    b.set(x: 0, y: 0, char: "X", style: Thaum::Rendering::Style.new(bold: true))
    @renderer.present(b)
    assert_includes @output.string, "\e[1m"
  end

  def test_dim
    b = buf(width: 1, height: 1)
    b.set(x: 0, y: 0, char: "X", style: Thaum::Rendering::Style.new(dim: true))
    @renderer.present(b)
    assert_includes @output.string, "\e[2m"
  end

  def test_italic
    b = buf(width: 1, height: 1)
    b.set(x: 0, y: 0, char: "X", style: Thaum::Rendering::Style.new(italic: true))
    @renderer.present(b)
    assert_includes @output.string, "\e[3m"
  end

  def test_underline
    b = buf(width: 1, height: 1)
    b.set(x: 0, y: 0, char: "X", style: Thaum::Rendering::Style.new(underline: true))
    @renderer.present(b)
    assert_includes @output.string, "\e[4m"
  end

  # --- Style: colors ---

  def test_named_fg_color
    b = buf(width: 1, height: 1)
    b.set(x: 0, y: 0, char: "X", style: Thaum::Rendering::Style.new(fg: :red))
    @renderer.present(b)
    assert_includes @output.string, "\e[31m"
  end

  def test_named_bg_color
    b = buf(width: 1, height: 1)
    b.set(x: 0, y: 0, char: "X", style: Thaum::Rendering::Style.new(bg: :blue))
    @renderer.present(b)
    assert_includes @output.string, "\e[44m"
  end

  def test_bright_fg_color
    b = buf(width: 1, height: 1)
    b.set(x: 0, y: 0, char: "X", style: Thaum::Rendering::Style.new(fg: :bright_cyan))
    @renderer.present(b)
    assert_includes @output.string, "\e[96m"
  end

  def test_hex_fg_color
    b = buf(width: 1, height: 1)
    b.set(x: 0, y: 0, char: "X", style: Thaum::Rendering::Style.new(fg: "#ff6b6b"))
    @renderer.present(b)
    assert_includes @output.string, "\e[38;2;255;107;107m"
  end

  def test_hex_bg_color
    b = buf(width: 1, height: 1)
    b.set(x: 0, y: 0, char: "X", style: Thaum::Rendering::Style.new(bg: "#1e1e2e"))
    @renderer.present(b)
    assert_includes @output.string, "\e[48;2;30;30;46m"
  end

  # --- Style transitions ---

  def test_resets_after_styled_cell_before_plain_cell
    b = buf(width: 2, height: 1)
    b.set(x: 0, y: 0, char: "A", style: Thaum::Rendering::Style.new(bold: true))
    b.set(x: 1, y: 0, char: "B")
    @renderer.present(b)
    out   = @output.string
    b_pos = out.index("B")
    assert out.index("\e[1m"), "bold sequence must be present"
    assert out[0...b_pos].include?("\e[0m"), "reset must appear before the unstyled char"
  end

  def test_no_redundant_reset_for_all_plain_cells
    b = buf(width: 3, height: 1)
    @renderer.present(b)
    resets = @output.string.scan("\e[0m").size
    assert resets <= 1, "plain buffer should have at most 1 reset (trailing), got #{resets}"
  end

  # --- Style: highlight ---

  def highlighted_output(capability, fg: "#cdd6f4", bg: "#313244")
    out = StringIO.new
    b = buf(width: 1, height: 1)
    b.set(x: 0, y: 0, char: "X", style: Thaum::Rendering::Style.new(fg: fg, bg: bg, highlight: true))
    Thaum::Rendering::Renderer.new(output: out, capability: capability).present(b)
    out.string
  end

  def test_highlight_reverses_video_at_16_colors_and_without_color
    assert_includes highlighted_output(:ansi), "\e[7m"
    assert_includes highlighted_output(:none), "\e[7m"
  end

  def test_highlight_changes_nothing_at_truecolor_and_256_colors
    refute_includes highlighted_output(:truecolor), "\e[7m"
    refute_includes highlighted_output(:"256"), "\e[7m"
  end

  # The terminal's palette picks a named color at every tier, so a
  # highlighted cell drawn in one may look like its neighbors anywhere.
  def test_highlight_reverses_video_at_every_tier_when_a_color_is_a_palette_name
    %i[truecolor 256 ansi none].each do |capability|
      assert_includes highlighted_output(capability, fg: :default, bg: :default), "\e[7m", capability
      assert_includes highlighted_output(capability, fg: :blue, bg: nil), "\e[7m", capability
      assert_includes highlighted_output(capability, fg: "#cdd6f4", bg: :black), "\e[7m", capability
    end
  end

  # A [hex, name] pair is drawn by its hex above 16 colors.
  def test_highlight_on_a_color_pair_changes_nothing_at_truecolor
    refute_includes highlighted_output(:truecolor, fg: ["#cdd6f4", :white], bg: ["#313244", :black]), "\e[7m"
  end

  # --- Style: colors at 16 colors ---

  def test_text_never_takes_the_named_color_of_its_background_at_16_colors
    out = StringIO.new
    b = buf(width: 1, height: 1)
    b.set(x: 0, y: 0, char: "X", style: Thaum::Rendering::Style.new(fg: "#616e88", bg: "#2e3440"))
    Thaum::Rendering::Renderer.new(output: out, capability: :ansi).present(b)

    assert_includes out.string, "\e[100m"
    refute_includes out.string, "\e[90m"
  end

  def test_a_cell_whose_fg_and_bg_are_the_same_color_keeps_it_at_16_colors
    out = StringIO.new
    b = buf(width: 1, height: 1)
    b.set(x: 0, y: 0, char: " ", style: Thaum::Rendering::Style.new(fg: "#89b4fa", bg: "#89b4fa", highlight: true))
    Thaum::Rendering::Renderer.new(output: out, capability: :ansi).present(b)

    assert_includes out.string, "\e[37m"
    assert_includes out.string, "\e[47m"
  end

  def test_highlight_ends_at_the_first_cell_without_it
    out = StringIO.new
    b = buf(width: 2, height: 1)
    b.set(x: 0, y: 0, char: "A", style: Thaum::Rendering::Style.new(highlight: true))
    b.set(x: 1, y: 0, char: "B", style: Thaum::Rendering::Style.new)
    Thaum::Rendering::Renderer.new(output: out, capability: :none).present(b)

    assert_includes out.string, "\e[7mA\e[0mB"
  end
end
