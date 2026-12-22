# frozen_string_literal: true

require "test_helper"

# Canvas draws one glyph per grapheme cluster, each at most 2 columns wide.
# Widgets that lay themselves out (cursor column, click ranges, column
# widths, highlight spans, horizontal scroll) must measure and slice text by
# the same rule, or what they compute disagrees with what lands on screen.
class TestClusterWidth < Minitest::Test
  ZWJ    = "‍"
  FAMILY = "\u{1F468}#{ZWJ}\u{1F469}#{ZWJ}\u{1F467}".freeze # 3 emoji joined: one 2-col glyph
  THUMBS = "\u{1F44D}\u{1F3FD}" # thumbs up + skin tone: one 2-col glyph

  def theme = Thaum::Themes[:catppuccin_mocha]

  def canvas_for(buf)
    Thaum::Rendering::Canvas.new(buffer: buf, rect: Thaum::Rect.new(x: 0, y: 0, width: buf.width, height: buf.height))
  end

  # Columns a string occupies once Canvas has drawn it on an empty row.
  def drawn_width(str)
    buf = Thaum::Rendering::Buffer.new(width: 40, height: 1)
    canvas_for(buf).text(content: str)
    (0...40).reverse_each.find { |x| buf.cell(x: x, y: 0).char != " " }.to_i + 1
  end

  def key(k) = Thaum::KeyEvent.new(key: k)

  # --- Thaum.display_width ---

  def test_display_width_matches_what_canvas_draws
    [FAMILY, THUMBS, "\u{1F3F3}\u{FE0F}#{ZWJ}\u{1F308}", "स्त्री", "#{FAMILY}ab", "a\u0085b", "a\rb"].each do |str|
      assert_equal drawn_width(str), Thaum.display_width(str), str.inspect
    end
  end

  # ASCII text is measured and sliced without walking clusters, but ASCII
  # control characters still count as the placeholder glyphs Canvas draws.
  def test_ascii_control_characters_count_as_placeholders
    ["a\rb", "a\tb", "a\r\nb", "\e[2J"].each do |str|
      assert_equal drawn_width(str), Thaum.display_width(str), str.inspect
    end
  end

  def test_ascii_slice_replaces_control_characters
    assert_equal "␉b␍", Thaum::Rendering::Glyphs.slice("a\tb\rc", start_col: 1, max_cols: 3)
    assert_equal "bc", Thaum::Rendering::Glyphs.slice("abcdef", start_col: 1, max_cols: 2)
    assert_equal "", Thaum::Rendering::Glyphs.slice("ab", start_col: 5, max_cols: 2)
  end

  # --- TextInput ---

  def focused_input(value)
    input = Thaum::TextInput.new(value: value)
    input.define_singleton_method(:focused?) { true }
    input
  end

  def render_input(input, width: 10)
    buf    = Thaum::Rendering::Buffer.new(width: width, height: 1)
    canvas = canvas_for(buf)
    calls  = []
    canvas.define_singleton_method(:cursor) { |**kw| calls << kw }
    input.render(canvas: canvas, theme: theme)
    [buf, calls.last]
  end

  def test_text_input_cursor_lands_after_drawn_cluster
    _buf, cursor = render_input(focused_input("#{FAMILY}ab"))
    assert_equal 4, cursor[:x]
  end

  def test_text_input_does_not_scroll_while_content_fits
    buf, cursor = render_input(focused_input("#{FAMILY}abcdef"), width: 10)
    assert_equal FAMILY, buf.cell(x: 0, y: 0).char
    assert_equal 8, cursor[:x]
  end

  def test_text_input_cursor_is_a_cluster_index
    assert_equal 3, Thaum::TextInput.new(value: "#{FAMILY}ab").cursor
  end

  def test_text_input_backspace_removes_whole_cluster
    input = Thaum::TextInput.new(value: "a#{THUMBS}")
    input.on_key(key(:backspace))
    assert_equal "a", input.value
    assert_equal 1, input.cursor
  end

  def test_text_input_arrows_and_delete_step_by_cluster
    input = Thaum::TextInput.new(value: "a#{FAMILY}b")
    input.on_key(key(:left))
    input.on_key(key(:left))
    assert_equal 1, input.cursor
    input.on_key(key(:delete))
    assert_equal "ab", input.value
    input.on_key(key(:right))
    assert_equal 2, input.cursor
  end

  def test_text_input_inserts_at_cluster_cursor
    input = Thaum::TextInput.new(value: "#{FAMILY}b")
    input.on_key(key(:left))
    input.on_key(key("x"))
    assert_equal "#{FAMILY}xb", input.value
    assert_equal 2, input.cursor
  end

  def test_text_input_cursor_follows_text_that_fuses_with_the_next_cluster
    input = Thaum::TextInput.new(value: "\u0301x") # a lone combining acute
    input.on_key(key(:home))
    input.on_key(key("e")) # "e" + U+0301 fuse into one cluster, "é"
    assert_equal 1, input.cursor
    input.on_key(key("z"))
    assert_equal "e\u0301zx", input.value
  end

  def test_text_input_cursor_follows_clusters_fused_by_backspace
    input = Thaum::TextInput.new(value: "\u1100x\u1161") # Hangul L jamo, x, V jamo
    input.on_key(key(:left))
    input.on_key(key(:backspace)) # removing "x" fuses the jamo into "가"
    assert_equal 1, input.cursor
  end

  # --- StatusBar ---

  def test_status_bar_click_ranges_match_drawn_label
    clicked = nil
    bar = Thaum::StatusBar.new(segments: [THUMBS, { label: "B", on_click: -> { clicked = :b } }])
    bar.render(canvas: canvas_for(Thaum::Rendering::Buffer.new(width: 20, height: 1)), theme: theme)
    # THUMBS (2) + " │ " (3) puts "B" at column 5.
    bar.on_mouse(Thaum::MouseEvent.new(button: :left, action: :press, abs_x: 5, abs_y: 0, x: 5, y: 0))
    assert_equal :b, clicked
  end

  # --- Table ---

  def test_table_columns_align_with_header
    buf   = Thaum::Rendering::Buffer.new(width: 20, height: 3)
    table = Thaum::Table.new(headers: %w[Who Age], rows: [[FAMILY, "9"]])
    table.render(canvas: canvas_for(buf), theme: theme)
    header_x = (0...20).find { |x| buf.cell(x: x, y: 0).char == "A" }
    row_x    = (0...20).find { |x| buf.cell(x: x, y: 2).char == "9" }
    assert_equal header_x, row_x
  end

  def test_table_truncation_never_cuts_a_cluster
    buf   = Thaum::Rendering::Buffer.new(width: 20, height: 3)
    table = Thaum::Table.new(headers: %w[A], rows: [["x#{FAMILY}y"]], widths: [3])
    table.render(canvas: canvas_for(buf), theme: theme)
    assert_equal(["x", FAMILY, ""], (0..2).map { |x| buf.cell(x: x, y: 2).char })
  end

  # --- Tabs ---

  def test_tabs_highlight_spans_drawn_label
    buf  = Thaum::Rendering::Buffer.new(width: 20, height: 1)
    tabs = Thaum::Tabs.new(labels: [FAMILY, "B"])
    tabs.render(canvas: canvas_for(buf), theme: theme)
    # " 👨‍👩‍👧 " is 4 columns; the next tab's highlight starts at 4.
    refute_equal theme.selection, buf.cell(x: 4, y: 0).style.bg
    assert_equal "B", buf.cell(x: 5, y: 0).char
  end

  # --- ScrollView ---

  def test_scroll_view_never_starts_mid_cluster
    buf = Thaum::Rendering::Buffer.new(width: 10, height: 1)
    sv  = Thaum::ScrollView.new(rows: ["#{FAMILY}abcdef"])
    sv.on_key(key(:right))
    sv.render(canvas: canvas_for(buf), theme: theme)
    # Column 1 is the right half of the family glyph, so the slice starts at "a".
    assert_equal "a", buf.cell(x: 0, y: 0).char
  end

  def test_scroll_view_horizontal_limit_uses_drawn_width
    sv = Thaum::ScrollView.new(rows: [FAMILY])
    5.times { sv.on_key(key(:right)) }
    assert_equal 1, sv.offset_x
  end
end
