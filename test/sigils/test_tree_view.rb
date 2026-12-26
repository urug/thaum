# frozen_string_literal: true

require "test_helper"
require "thaum/minitest"

class TestTreeView < Minitest::Test
  include Thaum::Test::SnapshotMatcher

  Node = Thaum::TreeView::Node

  WIDTH  = 16
  HEIGHT = 8

  def buffer = @buffer ||= Thaum::Rendering::Buffer.new(width: WIDTH, height: HEIGHT)

  def canvas(height: HEIGHT)
    Thaum::Rendering::Canvas.new(buffer: buffer, rect: Thaum::Rect.new(x: 0, y: 0, width: WIDTH, height: height))
  end

  def theme = @theme ||= Thaum::Themes[:catppuccin_mocha]

  # src/
  #   lib/
  #     a.rb
  #     b.rb
  #   main.rb
  # test/
  #   t.rb
  # README
  def roots
    @roots ||= Thaum::TreeView.from_hash(
      "src" => { "lib" => { "a.rb" => nil, "b.rb" => nil }, "main.rb" => nil },
      "test" => { "t.rb" => nil },
      "README" => nil
    )
  end

  def tree(**) = @tree ||= Thaum::TreeView.new(roots: roots, **)

  def press(key, view = tree) = view.on_key(Thaum::KeyEvent.new(key: key))

  def click(x:, y:, view: tree, button: :left, action: :press)
    view.on_mouse(Thaum::MouseEvent.new(button: button, action: action, x: x, y: y, abs_x: x, abs_y: y))
  end

  def capture(view = tree)
    emitted = []
    view.define_singleton_method(:emit) { |e| emitted << e }
    emitted
  end

  def node(*labels)
    labels.reduce(nil) do |parent, label|
      (parent ? parent.children : roots).find { |n| n.label == label }
    end
  end

  def labels_shown = tree.visible_nodes.map(&:label)

  # --- from_hash ---

  def test_from_hash_builds_nodes_with_empty_children_for_leaves
    assert_equal %w[src test README], roots.map(&:label)
    assert_equal [], node("README").children
    assert_equal %w[a.rb b.rb], node("src", "lib").children.map(&:label)
  end

  def test_from_hash_accepts_an_array_of_leaf_labels
    built = Thaum::TreeView.from_hash("docs" => %w[one two])
    assert_equal %w[one two], built.first.children.map(&:label)
    assert_equal [], built.first.children.first.children
  end

  # --- State ---

  def test_starts_collapsed_with_cursor_on_first_root
    assert_equal %w[src test README], labels_shown
    assert_equal 0, tree.cursor
    assert_same node("src"), tree.current
  end

  def test_empty_tree
    t = Thaum::TreeView.new(roots: [])
    assert_nil t.current
    assert_equal 0, t.cursor
    t.on_key(Thaum::KeyEvent.new(key: :down))
    t.on_key(Thaum::KeyEvent.new(key: :right))
    t.on_key(Thaum::KeyEvent.new(key: :left))
    t.render(canvas: canvas, theme: theme)
    assert_nil t.current
  end

  # --- Navigation ---

  def test_down_and_up_move_through_visible_rows_and_clamp
    press(:down)
    assert_same node("test"), tree.current
    press(:down)
    press(:down)
    assert_same node("README"), tree.current
    press(:up)
    press(:up)
    press(:up)
    assert_same node("src"), tree.current
  end

  def key(name, **) = Thaum::KeyEvent.new(key: name, **)

  # The keys a Sigil handed on, leaving out its own events.
  def passed_on(emitted) = emitted.grep(Thaum::KeyEvent)

  def test_up_on_the_first_node_is_passed_on
    emitted = capture
    up = key(:up)
    tree.on_key(up)
    assert_equal 1, passed_on(emitted).size
    assert_same up, passed_on(emitted).first
    assert_same node("src"), tree.current
  end

  def test_down_on_the_last_node_is_passed_on
    press(:end)
    emitted = capture
    down = key(:down)
    tree.on_key(down)
    assert_equal 1, passed_on(emitted).size
    assert_same down, passed_on(emitted).first
    assert_same node("README"), tree.current
  end

  def test_up_and_down_are_judged_by_visible_rows
    press(:right)
    press(:down)
    emitted = capture
    press(:down)
    press(:up)
    assert_empty passed_on(emitted)
    press(:end)
    tree.on_key(key(:down))
    assert_equal 1, passed_on(emitted).size
  end

  def test_arrows_on_an_empty_tree_are_passed_on
    empty = Thaum::TreeView.new(roots: [])
    emitted = capture(empty)
    press(:up, empty)
    press(:down, empty)
    assert_equal %i[up down], emitted.map(&:key)
  end

  def test_left_on_a_collapsed_top_level_node_is_passed_on
    emitted = capture
    left = key(:left)
    tree.on_key(left)
    assert_equal 1, passed_on(emitted).size
    assert_same left, passed_on(emitted).first
  end

  def test_left_on_an_expanded_top_level_node_collapses_it
    press(:right)
    emitted = capture
    press(:left)
    assert_empty passed_on(emitted)
    refute tree.expanded?(node("src"))
  end

  def test_left_on_a_nested_node_steps_out_and_is_not_passed_on
    press(:right)
    press(:right)
    emitted = capture
    press(:left)
    assert_empty passed_on(emitted)
    assert_same node("src"), tree.current
  end

  def test_right_on_a_leaf_is_passed_on
    press(:end)
    emitted = capture
    right = key(:right)
    tree.on_key(right)
    assert_equal 1, passed_on(emitted).size
    assert_same right, passed_on(emitted).first
  end

  def test_right_on_a_branch_is_not_passed_on
    emitted = capture
    press(:right)
    press(:right)
    assert_empty passed_on(emitted)
  end

  def test_right_on_a_node_still_to_load_is_not_passed_on
    lazy = Thaum::TreeView.new(roots: [Node.new(label: "lazy", children: nil)],
                               children_for: ->(_) { [Node.new(label: "kid", children: [])] })
    emitted = capture(lazy)
    press(:right, lazy)
    assert_empty passed_on(emitted)
    assert_equal %w[lazy kid], lazy.visible_nodes.map(&:label)
  end

  def test_a_ctrl_right_on_a_leaf_is_not_passed_on
    press(:end)
    emitted = capture
    tree.on_key(key(:right, ctrl: true))
    assert_empty passed_on(emitted)
  end

  def test_page_down_at_the_end_still_clamps
    press(:end)
    emitted = capture
    press(:page_down)
    assert_empty passed_on(emitted)
    assert_same node("README"), tree.current
  end

  def test_a_modified_arrow_at_an_edge_still_clamps
    emitted = capture
    tree.on_key(key(:up, shift: true))
    assert_empty passed_on(emitted)
  end

  def test_home_and_end
    press(:end)
    assert_same node("README"), tree.current
    press(:home)
    assert_same node("src"), tree.current
  end

  def test_right_expands_a_collapsed_branch_and_keeps_the_cursor
    press(:right)
    assert tree.expanded?(node("src"))
    assert_equal %w[src lib main.rb test README], labels_shown
    assert_same node("src"), tree.current
  end

  def test_right_on_an_expanded_branch_steps_into_its_first_child
    press(:right)
    press(:right)
    assert_same node("src", "lib"), tree.current
  end

  def test_right_on_a_leaf_does_nothing
    press(:end)
    press(:right)
    assert_same node("README"), tree.current
  end

  def test_left_collapses_an_expanded_branch
    press(:right)
    press(:left)
    refute tree.expanded?(node("src"))
    assert_same node("src"), tree.current
  end

  def test_left_on_a_child_jumps_to_its_parent
    press(:right)
    press(:right)
    press(:down) # main.rb
    press(:left)
    assert_same node("src"), tree.current
    assert tree.expanded?(node("src"))
  end

  def test_cursor_follows_its_node_when_a_branch_above_expands
    press(:down) # test
    tree.expand(node("src"))
    assert_same node("test"), tree.current
    assert_equal 3, tree.cursor
  end

  def test_collapsing_an_ancestor_of_the_cursor_moves_the_cursor_to_it
    tree.expand(node("src"))
    tree.expand(node("src", "lib"))
    tree.current = node("src", "lib", "b.rb")
    tree.collapse(node("src"))
    assert_same node("src"), tree.current
  end

  def test_setting_current_expands_its_ancestors
    tree.current = node("src", "lib", "a.rb")
    assert_equal %w[src lib a.rb b.rb main.rb test README], labels_shown
    assert_equal 2, tree.cursor
  end

  def test_setting_current_to_a_foreign_node_raises
    assert_raises(ArgumentError) { tree.current = Node.new(label: "stray", children: []) }
  end

  def test_page_down_and_page_up_clamp
    press(:page_down)
    assert_same node("README"), tree.current
    press(:page_up)
    assert_same node("src"), tree.current
  end

  def test_enter_toggles_a_branch
    press(:enter)
    assert tree.expanded?(node("src"))
    press(:enter)
    refute tree.expanded?(node("src"))
  end

  # --- Events ---

  def test_enter_on_a_leaf_emits_selected_with_the_node_path
    emitted = capture
    tree.expand(node("src"))
    tree.expand(node("src", "lib"))
    tree.current = node("src", "lib", "b.rb")
    press(:enter)
    assert_equal 1, emitted.size
    event = emitted.first
    assert_instance_of Thaum::TreeView::SelectedEvent, event
    assert_same node("src", "lib", "b.rb"), event.node
    assert_equal [node("src"), node("src", "lib"), node("src", "lib", "b.rb")], event.path
    assert(event.path.zip([node("src"), node("src", "lib"), node("src", "lib", "b.rb")]).all? { |a, b| a.equal?(b) })
  end

  def test_expand_and_collapse_emit_toggled
    emitted = capture
    press(:right)
    press(:left)
    assert_equal([[node("src"), true], [node("src"), false]], emitted.map { |e| [e.node, e.expanded] })
    assert(emitted.all?(Thaum::TreeView::ToggledEvent))
  end

  def test_unhandled_key_propagates
    emitted = capture
    evt = Thaum::KeyEvent.new(key: :f1)
    tree.on_key(evt)
    assert_equal [evt], emitted
  end

  # --- Lazy loading ---

  def test_children_for_loads_once_on_first_expand
    calls = []
    lazy = Node.new(label: "lazy")
    t = Thaum::TreeView.new(roots: [lazy], children_for: lambda { |n|
      calls << n
      [Node.new(label: "kid", children: [])]
    })
    t.on_key(Thaum::KeyEvent.new(key: :right))
    t.on_key(Thaum::KeyEvent.new(key: :left))
    t.on_key(Thaum::KeyEvent.new(key: :right))
    assert_equal 1, calls.size
    assert_same lazy, calls.first
    assert_equal %w[lazy kid], t.visible_nodes.map(&:label)
  end

  def test_unloaded_node_without_a_loader_is_a_leaf
    t = Thaum::TreeView.new(roots: [Node.new(label: "x")])
    refute t.expandable?(t.current)
  end

  def test_unloaded_node_with_a_loader_is_expandable_until_it_loads_empty
    t = Thaum::TreeView.new(roots: [Node.new(label: "x")], children_for: ->(_) { [] })
    assert t.expandable?(t.current)
    t.on_key(Thaum::KeyEvent.new(key: :right))
    refute t.expandable?(t.current)
    refute t.expanded?(t.current)
  end

  def test_a_raising_loader_leaves_the_node_unloaded_and_retries
    attempts = 0
    lazy = Node.new(label: "flaky")
    t = Thaum::TreeView.new(roots: [lazy], children_for: lambda { |_|
      attempts += 1
      raise "boom" if attempts == 1

      [Node.new(label: "kid", children: [])]
    })
    _out, err = capture_io { t.on_key(Thaum::KeyEvent.new(key: :right)) }
    assert_match(/boom/, err)
    assert_nil lazy.children
    refute t.expanded?(lazy)

    t.on_key(Thaum::KeyEvent.new(key: :right))
    assert t.expanded?(lazy)
    assert_equal %w[kid], lazy.children.map(&:label)
  end

  def test_a_loader_returning_nil_is_reported_and_retried
    lazy = Node.new(label: "lazy")
    t = Thaum::TreeView.new(roots: [lazy], children_for: ->(_) {})
    _out, err = capture_io { t.on_key(Thaum::KeyEvent.new(key: :right)) }
    assert_match(/children_for returned nil/, err)
    assert_nil lazy.children
    refute t.expanded?(lazy)
  end

  # --- Mouse ---

  def test_click_selects_the_row
    tree.render(canvas: canvas, theme: theme)
    click(x: 4, y: 2)
    assert_same node("README"), tree.current
    refute tree.expanded?(node("src"))
  end

  def test_click_on_the_disclosure_glyph_toggles
    emitted = capture
    tree.render(canvas: canvas, theme: theme)
    click(x: 0, y: 1)
    assert tree.expanded?(node("test"))
    assert_same node("test"), tree.current
    assert_equal [true], emitted.map(&:expanded)
  end

  def test_click_on_a_nested_glyph_toggles_it
    tree.expand(node("src"))
    tree.render(canvas: canvas, theme: theme)
    click(x: 2, y: 1) # "├─▸ lib": the glyph is in column 2
    assert tree.expanded?(node("src", "lib"))
  end

  def test_click_below_the_last_row_is_ignored
    tree.render(canvas: canvas, theme: theme)
    click(x: 0, y: 6)
    assert_same node("src"), tree.current
  end

  def test_release_and_drag_do_not_select
    tree.render(canvas: canvas, theme: theme)
    click(x: 4, y: 2, action: :release)
    click(x: 4, y: 2, action: :drag)
    assert_same node("src"), tree.current
  end

  # --- Rendering ---

  def test_renders_guides_and_disclosure_glyphs
    tree.expand(node("src"))
    tree.expand(node("src", "lib"))
    tree.render(canvas: canvas, theme: theme)
    assert_snapshot(actual: buffer.to_text_snapshot, name: "tree_view/expanded")
  end

  def test_guides_continue_under_open_siblings_and_stop_under_last_children
    t = Thaum::TreeView.new(roots: Thaum::TreeView.from_hash(
      "src" => { "lib" => { "a.rb" => nil, "b.rb" => nil }, "main.rb" => nil },
      "last" => { "only" => { "deep" => nil } }
    ))
    t.visible_nodes.each { |n| t.expand(n) } while t.visible_nodes.any? { |n| t.expandable?(n) && !t.expanded?(n) }
    t.render(canvas: canvas, theme: theme)
    assert_snapshot(actual: buffer.to_text_snapshot, name: "tree_view/nested")
  end

  def test_selected_row_is_highlighted_and_others_are_not
    press(:down)
    tree.render(canvas: canvas, theme: theme)
    selected = buffer.cell(x: 3, y: 1).style
    other    = buffer.cell(x: 3, y: 0).style
    assert selected.highlight
    assert_equal theme.selection, selected.bg
    assert_equal theme.selection_fg, selected.fg
    refute other.highlight
    assert_equal theme.bg, other.bg
  end

  def test_whole_selected_row_including_guides_is_highlighted
    tree.expand(node("src"))
    tree.current = node("src", "main.rb")
    tree.render(canvas: canvas, theme: theme)
    (0...WIDTH).each { |x| assert buffer.cell(x: x, y: 2).style.highlight, "column #{x}" }
  end

  def test_guides_are_dim_on_unselected_rows
    tree.expand(node("src"))
    tree.render(canvas: canvas, theme: theme)
    assert_equal theme.dim, buffer.cell(x: 0, y: 1).style.fg
    assert_equal theme.fg, buffer.cell(x: 4, y: 1).style.fg
  end

  def test_labels_are_sanitized
    t = Thaum::TreeView.new(roots: [Node.new(label: "a\e[31mb\nc", children: [])])
    t.render(canvas: canvas, theme: theme)
    refute_includes buffer.row_text(y: 0), "\e"
    refute_includes buffer.row_text(y: 0), "\n"
  end

  def test_selected_label_in_another_encoding_renders
    latin1 = (+"caf\xE9").force_encoding("ISO-8859-1")
    t = Thaum::TreeView.new(roots: Thaum::TreeView.from_hash("src" => { latin1 => nil }))
    t.current = t.roots.first.children.first
    t.render(canvas: canvas, theme: theme)
    assert_equal "└── café", buffer.row_text(y: 1).rstrip
  end

  def test_render_clears_highlight_left_on_the_canvas
    canvas.fill(fg: theme.fg, bg: theme.selection, highlight: true)
    tree.render(canvas: canvas, theme: theme)
    refute buffer.cell(x: 8, y: 1).style.highlight, "unselected row"
    refute buffer.cell(x: 0, y: 6).style.highlight, "blank space below the rows"
  end

  # --- Replacing roots ---

  def fresh_roots
    Thaum::TreeView.from_hash(
      "src" => { "lib" => { "a.rb" => nil, "b.rb" => nil }, "main.rb" => nil },
      "test" => { "t.rb" => nil },
      "README" => nil
    )
  end

  def highlighted_rows
    (0...HEIGHT).select { |y| buffer.cell(x: WIDTH - 1, y: y).style.highlight }
  end

  def test_setting_roots_requests_a_render
    redraws = 0
    tree.define_singleton_method(:request_redraw) { redraws += 1 }
    tree.roots = fresh_roots
    assert_equal 1, redraws
  end

  def test_new_nodes_start_collapsed_with_the_cursor_on_the_first_row
    tree.current = node("src", "lib", "a.rb")
    new_roots = fresh_roots
    tree.roots = new_roots
    assert_equal %w[src test README], labels_shown
    assert_same new_roots.first, tree.current
    tree.render(canvas: canvas, theme: theme)
    assert_equal [0], highlighted_rows
  end

  def test_reused_nodes_keep_their_expansion_and_the_cursor
    tree.current = node("src", "lib", "a.rb")
    tree.roots = [node("test"), node("src")]
    assert_equal %w[test src lib a.rb b.rb main.rb], labels_shown
    assert_same node("src", "lib", "a.rb"), tree.current
    assert_equal 3, tree.cursor
  end

  def test_a_reused_cursor_node_under_a_new_parent_is_revealed
    tree.current = node("src", "lib", "a.rb")
    wrap = Node.new(label: "wrap", children: [node("src", "lib")])
    tree.roots = [wrap]
    assert_equal %w[wrap lib a.rb b.rb], labels_shown
    assert_same node("src", "lib", "a.rb"), tree.current
    assert tree.expanded?(wrap)
  end

  def test_new_roots_show_up_after_the_rows_were_read
    tree.visible_nodes
    tree.roots = [Node.new(label: "fresh", children: [])]
    assert_equal %w[fresh], labels_shown
  end

  def test_expansion_of_a_dropped_node_is_forgotten
    src = node("src")
    tree.expand(src)
    tree.roots = [node("README")]
    tree.roots = [src]
    refute tree.expanded?(src)
  end

  def test_equal_but_distinct_branches_keep_their_own_expansion
    twins = Array.new(2) { Node.new(label: "dir", children: [Node.new(label: "f", children: [])]) }
    t = Thaum::TreeView.new(roots: twins)
    twins.each { |n| t.expand(n) }
    t.roots = twins
    assert(twins.all? { |n| t.expanded?(n) })
    assert_equal %w[dir f dir f], t.visible_nodes.map(&:label)
  end

  def test_key_carries_expansion_and_the_cursor_to_matching_new_nodes
    t = Thaum::TreeView.new(roots: roots, key: :label.to_proc)
    t.current = node("src", "lib", "b.rb")
    new_roots = fresh_roots
    t.roots = new_roots
    assert_equal %w[src lib a.rb b.rb main.rb test README], t.visible_nodes.map(&:label)
    assert_same new_roots.first.children.first.children.last, t.current
    assert t.expanded?(new_roots.first)
    refute t.expanded?(node("src"))
  end

  def test_key_with_no_match_for_the_cursor_falls_back_to_the_first_row
    t = Thaum::TreeView.new(roots: roots, key: :label.to_proc)
    t.current = node("README")
    new_roots = Thaum::TreeView.from_hash("src" => { "x" => nil })
    t.roots = new_roots
    assert_same new_roots.first, t.current
  end

  def test_key_does_not_expand_or_load_an_unloaded_match
    calls = 0
    loader = lambda { |_|
      calls += 1
      [Node.new(label: "kid", children: [])]
    }
    t = Thaum::TreeView.new(roots: [Node.new(label: "lazy")], children_for: loader, key: :label.to_proc)
    t.expand(t.current)
    t.roots = [Node.new(label: "lazy")]
    assert_equal 1, calls
    refute t.expanded?(t.current)
    assert_equal %w[lazy], t.visible_nodes.map(&:label)
  end

  def test_key_reveals_a_matched_cursor_under_a_collapsed_parent
    t = Thaum::TreeView.new(roots: roots, key: :label.to_proc)
    t.current = node("src", "lib", "a.rb")
    new_roots = Thaum::TreeView.from_hash("source" => { "lib" => { "a.rb" => nil } })
    t.roots = new_roots
    assert_equal %w[source lib a.rb], t.visible_nodes.map(&:label)
    assert_equal "a.rb", t.current.label
    assert_same new_roots.first.children.first.children.first, t.current
  end

  def test_nil_keys_do_not_match
    old = [Node.new(label: "a", children: []), Node.new(label: "b", children: [])]
    t = Thaum::TreeView.new(roots: old, key: :value.to_proc)
    t.current = old.last
    new_roots = [Node.new(label: "c", children: [], value: 1), Node.new(label: "d", children: [])]
    t.roots = new_roots
    assert_same new_roots.first, t.current
  end

  def test_the_first_node_with_a_duplicate_key_wins
    t = Thaum::TreeView.new(roots: roots, key: :label.to_proc)
    t.current = node("README")
    new_roots = Thaum::TreeView.from_hash("x" => nil, "README" => nil, "y" => { "README" => nil })
    t.roots = new_roots
    assert_same new_roots[1], t.current
  end

  def test_a_raising_key_is_reported_and_falls_back_to_identity
    t = Thaum::TreeView.new(roots: roots, key: ->(_) { raise "boom" })
    t.current = node("src", "main.rb")
    _out, err = capture_io { t.roots = [node("test"), node("src")] }
    assert_match(/boom/, err)
    assert_same node("src", "main.rb"), t.current
    assert_equal %w[test src lib main.rb], t.visible_nodes.map(&:label)
  end

  def test_setting_roots_clamps_the_scroll_offset
    t = deep_tree
    t.render(canvas: canvas(height: 5), theme: theme)
    2.times { click(x: 0, y: 0, view: t, button: :wheel_down, action: :scroll) }
    assert_equal 5, t.offset
    t.roots = Thaum::TreeView.from_hash("a" => nil, "b" => nil, "c" => nil, "d" => nil, "e" => nil, "f" => nil)
    assert_equal 1, t.offset
  end

  def test_setting_empty_roots
    tree.current = node("src", "lib", "a.rb")
    tree.roots = []
    assert_nil tree.current
    assert_equal 0, tree.cursor
    assert_equal 0, tree.offset
    press(:down)
    press(:right)
    press(:enter)
    tree.render(canvas: canvas, theme: theme)
    assert_equal "", buffer.row_text(y: 0).rstrip
    new_roots = fresh_roots
    tree.roots = new_roots
    assert_same new_roots.first, tree.current
  end

  # --- Repaint ---

  def test_programmatic_changes_request_a_render
    redraws = 0
    tree.define_singleton_method(:request_redraw) { redraws += 1 }
    tree.expand(node("src"))
    tree.collapse(node("src"))
    tree.current = node("src", "lib", "a.rb")
    assert_equal 3, redraws
  end

  def test_no_op_expand_and_collapse_do_not_request_a_render
    redraws = 0
    tree.define_singleton_method(:request_redraw) { redraws += 1 }
    tree.collapse(node("src"))
    tree.expand(node("README"))
    assert_equal 0, redraws
  end

  def test_a_lazy_node_that_loads_empty_requests_a_render
    t = Thaum::TreeView.new(roots: [Node.new(label: "x")], children_for: ->(_) { [] })
    redraws = 0
    t.define_singleton_method(:request_redraw) { redraws += 1 }
    t.expand(t.current)
    assert_equal 1, redraws
  end

  # --- Row cache ---
  #
  # Each invalidation test reads the rows first, so a cache that isn't
  # dropped would serve the old ones.

  def test_a_keypress_and_render_reuse_the_visible_rows
    tree.expand(node("src"))
    walks = 0
    rows_class = Thaum::TreeView.const_get(:Rows)
    original = rows_class.method(:new)
    rows_class.define_singleton_method(:new) { |**kw| (walks += 1) && original.call(**kw) }
    press(:down)
    tree.render(canvas: canvas, theme: theme)
    press(:up)
    tree.render(canvas: canvas, theme: theme)
    assert_equal 1, walks
  ensure
    rows_class.singleton_class.remove_method(:new)
  end

  def test_expand_refreshes_the_rows
    labels_shown
    tree.expand(node("src"))
    assert_equal %w[src lib main.rb test README], labels_shown
  end

  def test_collapse_refreshes_the_rows
    tree.expand(node("src"))
    labels_shown
    tree.collapse(node("src"))
    assert_equal %w[src test README], labels_shown
  end

  def test_setting_current_refreshes_the_rows_and_the_cursor
    labels_shown
    tree.current = node("src", "lib", "b.rb")
    assert_equal %w[src lib a.rb b.rb main.rb test README], labels_shown
    assert_equal 3, tree.cursor
  end

  def test_lazy_children_appear_once_loaded
    lazy = Node.new(label: "lazy")
    t = Thaum::TreeView.new(roots: [lazy], children_for: ->(_) { [Node.new(label: "kid", children: [])] })
    t.visible_nodes
    t.expand(lazy)
    assert_equal %w[lazy kid], t.visible_nodes.map(&:label)
  end

  def test_invalidate_rows_picks_up_nodes_changed_in_place
    tree.expand(node("src"))
    labels_shown
    node("src").children << Node.new(label: "new.rb", children: [])
    redraws = 0
    tree.define_singleton_method(:request_redraw) { redraws += 1 }
    tree.invalidate_rows
    assert_equal %w[src lib main.rb new.rb test README], labels_shown
    assert_equal 1, redraws
  end

  def test_invalidate_rows_moves_the_cursor_off_a_removed_node_to_its_parent
    tree.current = node("src", "lib", "b.rb")
    labels_shown
    node("src", "lib").children.pop
    tree.invalidate_rows
    assert_same node("src", "lib"), tree.current
    assert_equal 1, tree.cursor
  end

  def test_invalidate_rows_moves_the_cursor_to_the_nearest_ancestor_still_shown
    roots.push(roots.shift) # so src isn't the first root, where the cursor would go anyway
    tree.current = node("src", "lib", "b.rb")
    labels_shown
    node("src").children.shift # lib, and b.rb with it
    tree.invalidate_rows
    assert_same node("src"), tree.current
  end

  def test_invalidate_rows_moves_the_cursor_to_the_first_root_when_its_root_is_gone
    tree.current = node("src", "lib", "b.rb")
    labels_shown
    roots.shift
    tree.invalidate_rows
    assert_same node("test"), tree.current
  end

  def test_invalidate_rows_ignores_the_ancestors_of_an_earlier_cursor
    tree.current = node("src", "lib", "b.rb")
    labels_shown
    tree.invalidate_rows
    tree.current = node("test", "t.rb") # rows not rebuilt in between
    node("test").children.pop
    tree.invalidate_rows
    assert_same node("test"), tree.current # t.rb's parent, not lib, under the old cursor's ancestors
  end

  def test_invalidate_rows_clears_the_cursor_when_the_tree_is_emptied
    labels_shown
    roots.clear
    tree.invalidate_rows
    assert_nil tree.current
    press(:left)
    press(:enter)
  end

  def test_keys_after_removing_the_current_node_act_on_the_tree_as_it_is
    tree.current = node("src", "lib", "b.rb")
    labels_shown
    removed = node("src", "lib").children.pop
    tree.invalidate_rows
    emitted = capture
    press(:enter) # lib: toggles closed, no SelectedEvent for b.rb
    refute(emitted.any? { |e| e.is_a?(Thaum::TreeView::SelectedEvent) && e.node.equal?(removed) })
    press(:left)
    assert_same node("src"), tree.current
  end

  def test_left_and_enter_ignore_a_current_node_removed_without_invalidating
    tree.current = node("src", "lib", "b.rb")
    labels_shown
    node("src", "lib").children.pop
    emitted = capture
    press(:left)
    press(:enter)
    assert_empty emitted
  end

  def test_left_ignores_an_expanded_current_node_removed_without_invalidating
    tree.current = node("src", "lib", "a.rb")
    lib = tree.current = node("src", "lib")
    labels_shown
    node("src").children.shift
    emitted = capture
    press(:left)
    assert_empty emitted
    assert tree.expanded?(lib)
  end

  def test_visible_nodes_cannot_be_used_to_change_the_rows
    tree.visible_nodes.clear
    assert_equal %w[src test README], labels_shown
  end

  def test_cursor_finds_the_first_row_of_a_node_shown_twice
    shared = Node.new(label: "shared", children: [])
    t = Thaum::TreeView.new(roots: [Node.new(label: "a", children: [shared]), shared])
    t.expand(t.roots.first)
    t.current = shared
    assert_equal 1, t.cursor
  end

  # --- Scrolling ---

  def deep_tree
    Thaum::TreeView.new(roots: Thaum::TreeView.from_hash((0..9).to_h { |i| ["n#{i}", nil] }))
  end

  def test_scrolls_to_keep_the_cursor_visible
    t = deep_tree
    7.times { t.on_key(Thaum::KeyEvent.new(key: :down)) }
    t.render(canvas: canvas(height: 5), theme: theme)
    assert_equal "  n3", buffer.row_text(y: 0).rstrip
    assert_equal "  n7", buffer.row_text(y: 4).rstrip
  end

  def test_scrolling_back_up_only_moves_once_the_cursor_leaves_the_top
    t = deep_tree
    7.times { t.on_key(Thaum::KeyEvent.new(key: :down)) }
    t.render(canvas: canvas(height: 5), theme: theme)
    2.times { t.on_key(Thaum::KeyEvent.new(key: :up)) }
    t.render(canvas: canvas(height: 5), theme: theme)
    assert_equal "  n3", buffer.row_text(y: 0).rstrip
    3.times { t.on_key(Thaum::KeyEvent.new(key: :up)) }
    t.render(canvas: canvas(height: 5), theme: theme)
    assert_equal "  n2", buffer.row_text(y: 0).rstrip
  end

  def test_click_maps_through_the_scroll_offset
    t = deep_tree
    7.times { t.on_key(Thaum::KeyEvent.new(key: :down)) }
    t.render(canvas: canvas(height: 5), theme: theme)
    click(x: 3, y: 0, view: t)
    assert_equal "n3", t.current.label
  end

  def test_wheel_scrolls_the_viewport_without_moving_the_cursor
    t = deep_tree
    t.render(canvas: canvas(height: 5), theme: theme)
    click(x: 0, y: 0, view: t, button: :wheel_down, action: :scroll)
    t.render(canvas: canvas(height: 5), theme: theme)
    assert_equal "  n3", buffer.row_text(y: 0).rstrip
    assert_equal "n0", t.current.label
  end

  def test_wheel_does_not_scroll_past_the_last_page
    t = deep_tree
    t.render(canvas: canvas(height: 5), theme: theme)
    4.times { click(x: 0, y: 0, view: t, button: :wheel_down, action: :scroll) }
    t.render(canvas: canvas(height: 5), theme: theme)
    assert_equal "  n5", buffer.row_text(y: 0).rstrip
  end

  def test_a_key_after_wheeling_brings_the_cursor_back_into_view
    t = deep_tree
    t.render(canvas: canvas(height: 5), theme: theme)
    3.times { click(x: 0, y: 0, view: t, button: :wheel_down, action: :scroll) }
    t.on_key(Thaum::KeyEvent.new(key: :down))
    t.render(canvas: canvas(height: 5), theme: theme)
    assert_equal "  n1", buffer.row_text(y: 0).rstrip
  end

  def test_an_arrow_passed_on_at_the_edge_keeps_the_wheel_scroll
    t = deep_tree
    t.render(canvas: canvas(height: 5), theme: theme)
    click(x: 0, y: 0, view: t, button: :wheel_down, action: :scroll)
    t.on_key(Thaum::KeyEvent.new(key: :up))
    t.render(canvas: canvas(height: 5), theme: theme)
    assert_equal "  n3", buffer.row_text(y: 0).rstrip
    assert_equal "n0", t.current.label
  end

  # --- A frame or a read is not input ---

  # A TreeView over a fresh copy of the fixture, expanded down to a.rb with
  # the cursor on it and its rows built.
  def on_a_rb
    fresh = Thaum::TreeView.from_hash("src" => { "lib" => { "a.rb" => nil, "b.rb" => nil }, "main.rb" => nil },
                                      "test" => { "t.rb" => nil }, "README" => nil)
    src = fresh[0]
    lib = src.children[0]
    t = Thaum::TreeView.new(roots: fresh)
    t.current = lib.children[0]
    t.visible_nodes
    [t, src, lib, lib.children[0]]
  end

  # Whether a frame or a read of the cursor fell between removing a.rb in
  # place and putting it back must not change where the cursor ends up.
  def test_cursor_after_removal_and_return_is_the_same_with_or_without_a_frame_or_a_read
    between = [nil, ->(t) { t.render(canvas: canvas, theme: theme) }, lambda(&:current), lambda(&:cursor)]
    results = between.map do |step|
      t, _src, lib, a = on_a_rb
      lib.children.delete(a)
      t.invalidate_rows
      step&.call(t)
      lib.children.unshift(a)
      t.invalidate_rows
      [t.current.label, t.cursor]
    end
    assert_equal [["a.rb", 2]] * 4, results
  end

  # Where the cursor goes when its Node is removed is decided by where input
  # last put it, not by rows a frame happened to build after a move in place.
  def test_ancestor_after_a_move_and_removal_is_the_same_with_or_without_a_frame
    results = [false, true].map do |frame_between|
      t, src, lib, a = on_a_rb
      lib.children.delete(a)
      src.children.push(a)
      t.invalidate_rows
      t.render(canvas: canvas, theme: theme) if frame_between
      src.children.delete(a)
      t.invalidate_rows
      t.current.label
    end
    assert_equal %w[lib lib], results
  end

  def test_an_unrelated_invalidate_after_a_frame_keeps_the_nearest_ancestor
    results = [false, true].map do |frame_between|
      t, _src, lib, a = on_a_rb
      lib.children.delete(a)
      t.invalidate_rows
      t.render(canvas: canvas, theme: theme) if frame_between
      t.invalidate_rows
      t.current.label
    end
    assert_equal %w[lib lib], results
  end

  # A key acts on the cursor where it is shown, so it stays there when the
  # removed Node comes back.
  def test_a_key_settles_the_cursor_off_a_removed_node
    t, _src, lib, a = on_a_rb
    lib.children.delete(a)
    t.invalidate_rows
    t.on_key(Thaum::KeyEvent.new(key: "x"))
    lib.children.unshift(a)
    t.invalidate_rows
    assert_same lib, t.current
  end

  def test_render_highlights_the_node_the_cursor_falls_back_to
    t, _src, lib, a = on_a_rb
    lib.children.delete(a)
    t.invalidate_rows
    t.render(canvas: canvas, theme: theme)
    assert_equal 1, t.cursor
    assert buffer.cell(x: 2, y: 1).style.highlight, "lib's row is highlighted"
  end

  def test_right_on_an_open_node_emptied_in_place_leaves_the_cursor_on_it
    tree.current = node("src", "lib")
    tree.expand(node("src", "lib"))
    node("src", "lib").children.clear
    tree.invalidate_rows
    press(:right)
    assert_same node("src", "lib"), tree.current
  end
end
