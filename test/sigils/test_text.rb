# frozen_string_literal: true

require "test_helper"
require "minitest/mock"

class TestTextWidget < Minitest::Test
  def buffer = @buffer ||= Thaum::Rendering::Buffer.new(width: 20, height: 5)

  def canvas
    @canvas ||= Thaum::Rendering::Canvas.new(buffer: buffer,
                                             rect: Thaum::Rect.new(x: 0, y: 0, width: 20, height: 5))
  end

  def theme = @theme ||= Thaum::Themes[:catppuccin_mocha]

  def test_renders_content
    sigil = Thaum::Text.new(content: "hello")
    sigil.render(canvas: canvas, theme: theme)
    assert_equal "hello", buffer.row_text(y: 0).strip
  end

  def test_fills_its_whole_rect_with_theme_bg
    canvas.fill(char: "x", bg: theme.selection)
    Thaum::Text.new(content: "hi").render(canvas: canvas, theme: theme)

    cells = (0...5).flat_map { |y| (0...20).map { |x| buffer.cell(x: x, y: y) } }
    assert(cells.all? { |c| c.style.bg == theme.bg }, "every cell should have theme.bg")
    assert_equal "hi", buffer.row_text(y: 0).strip
    assert_equal "", buffer.row_text(y: 1).strip
  end

  def test_bg_token_fills_whole_rect_with_that_theme_color
    canvas.fill(char: "x", bg: theme.selection)
    Thaum::Text.new(content: "hi", bg: :bar_bg).render(canvas: canvas, theme: theme)

    cells = (0...5).flat_map { |y| (0...20).map { |x| buffer.cell(x: x, y: y) } }
    assert(cells.all? { |c| c.style.bg == theme.bar_bg }, "every cell should have theme.bar_bg")
    assert_equal theme.fg, buffer.cell(x: 0, y: 0).style.fg
    assert_equal "hi", buffer.row_text(y: 0).strip
  end

  def test_unknown_bg_token_raises_at_construction
    error = assert_raises(ArgumentError) { Thaum::Text.new(content: "x", bg: :nope) }
    assert_match(/nope/, error.message)
  end

  def test_hex_bg_fills_with_that_color
    Thaum::Text.new(content: "hi", bg: "#ff0000").render(canvas: canvas, theme: theme)

    assert_equal "#ff0000", buffer.cell(x: 0, y: 0).style.bg
    assert_equal "#ff0000", buffer.cell(x: 19, y: 4).style.bg
  end

  def test_ansi_name_symbol_bg_is_rejected
    error = assert_raises(ArgumentError) { Thaum::Text.new(content: "x", bg: :red) }
    assert_match(/Text bg:/, error.message)
  end

  def test_bg_token_resolves_against_the_theme_passed_to_render
    sigil = Thaum::Text.new(content: "hi", bg: :bar_bg)
    other = theme.with(bar_bg: "#123456")

    sigil.render(canvas: canvas, theme: other)

    assert_equal "#123456", buffer.cell(x: 0, y: 0).style.bg
  end

  def test_fg_token_draws_the_content_in_that_theme_color
    Thaum::Text.new(content: "hi", fg: :accent).render(canvas: canvas, theme: theme)

    assert_equal theme.accent, buffer.cell(x: 0, y: 0).style.fg
    assert_equal theme.accent, buffer.cell(x: 1, y: 0).style.fg
  end

  def test_bar_tokens_draw_a_label_in_the_themes_bar_colors
    bar = theme.with(bar_fg: "#abcdef")
    Thaum::Text.new(content: "hi", bg: :bar_bg, fg: :bar_fg).render(canvas: canvas, theme: bar)

    assert_equal "#abcdef", buffer.cell(x: 0, y: 0).style.fg
    assert_equal bar.bar_bg, buffer.cell(x: 0, y: 0).style.bg
  end

  def test_hex_fg_draws_the_content_in_that_color
    Thaum::Text.new(content: "hi", fg: "#ff0000").render(canvas: canvas, theme: theme)

    assert_equal "#ff0000", buffer.cell(x: 0, y: 0).style.fg
  end

  def test_unknown_fg_token_raises_at_construction
    error = assert_raises(ArgumentError) { Thaum::Text.new(content: "x", fg: :nope) }
    assert_match(/Text fg:.*nope/, error.message)
  end

  def test_fg_token_resolves_against_the_theme_passed_to_render
    sigil = Thaum::Text.new(content: "hi", fg: :accent)

    sigil.render(canvas: canvas, theme: theme.with(accent: "#123456"))

    assert_equal "#123456", buffer.cell(x: 0, y: 0).style.fg
  end

  def test_not_focusable
    refute Thaum::Text.new(content: "x").focusable?
  end

  def test_align_center
    sigil = Thaum::Text.new(content: "hi", align: :center)
    sigil.render(canvas: canvas, theme: theme)
    row = buffer.row_text(y: 0)
    # "hi" centered in 20 cols → 9 spaces + "hi" + 9 spaces
    assert_equal "hi", row.strip
    assert_operator row.index("h"), :>=, 8
  end

  def test_align_right
    sigil = Thaum::Text.new(content: "hi", align: :right)
    sigil.render(canvas: canvas, theme: theme)
    row = buffer.row_text(y: 0)
    assert_equal "hi", row.strip
    assert_equal 18, row.index("h")
  end

  def test_content_can_be_updated_after_initialize
    sigil = Thaum::Text.new(content: "before")
    sigil.content = "after"

    sigil.render(canvas: canvas, theme: theme)
    assert_equal "after", buffer.row_text(y: 0).strip
  end

  def test_content_can_be_proc
    value = "one"
    sigil = Thaum::Text.new(content: -> { value })

    sigil.render(canvas: canvas, theme: theme)
    assert_equal "one", buffer.row_text(y: 0).strip

    value = "two"
    sigil.render(canvas: canvas, theme: theme)
    assert_equal "two", buffer.row_text(y: 0).strip
  end

  # content is commonly set from a timer callback or an Action — off the
  # input path, where dispatch does not auto-dirty — so the writer has to
  # request the repaint itself.
  def test_setting_content_requests_a_render
    rerendered = false
    sigil = Thaum::Text.new(content: "before")
    sigil.define_singleton_method(:request_render) { rerendered = true }

    sigil.content = "after"

    assert rerendered
    assert_equal "after", sigil.content
  end

  def test_setting_equal_content_does_not_request_a_render
    rerendered = false
    sigil = Thaum::Text.new(content: "same")
    sigil.define_singleton_method(:request_render) { rerendered = true }

    sigil.content = "same"

    refute rerendered
  end

  def test_content_size_is_the_lines_it_draws
    assert_equal({ width: 5, height: 1 }, Thaum::Text.new(content: "hello").content_size(width: 80, height: 24))
    assert_equal({ width: 4, height: 1 }, Thaum::Text.new(content: "日本").content_size(width: 80, height: 24))
    assert_equal({ width: 2, height: 1 }, Thaum::Text.new(content: -> { "hi" }).content_size(width: 80, height: 24))
  end

  def test_content_size_of_wrapped_text_depends_on_the_width_offered
    text = Thaum::Text.new(content: "one two three", wrap: :word)

    assert_equal({ width: 13, height: 1 }, text.content_size(width: 80, height: 24))
    assert_equal({ width: 7, height: 2 }, text.content_size(width: 8, height: 24))
  end

  def test_content_size_measures_without_a_canvas
    text = Thaum::Text.new(content: "one two three", wrap: :word)
    no_canvas = ->(**) { flunk "content_size built a Canvas; layout runs before there is a buffer" }

    Thaum::Rendering::Canvas.stub(:new, no_canvas) do
      assert_equal({ width: 7, height: 2 }, text.content_size(width: 8, height: 24))
    end
  end
end
