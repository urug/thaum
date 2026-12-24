# frozen_string_literal: true

require "test_helper"

# children_for returning TreeView::PENDING: the node shows a placeholder row
# until the app calls loaded or load_failed from the main loop.
class TestTreeViewAsync < Minitest::Test
  Node = Thaum::TreeView::Node

  WIDTH  = 20
  HEIGHT = 6

  def buffer = @buffer ||= Thaum::Rendering::Buffer.new(width: WIDTH, height: HEIGHT)

  def canvas(height: HEIGHT)
    Thaum::Rendering::Canvas.new(buffer: buffer, rect: Thaum::Rect.new(x: 0, y: 0, width: WIDTH, height: height))
  end

  def theme = Thaum::Themes[:catppuccin_mocha]

  def setup
    @requests = []
    @remote   = Node.new(label: "remote")
    @after    = Node.new(label: "after", children: [])
    @tree     = Thaum::TreeView.new(roots: [@remote, @after], children_for: lambda { |n|
      @requests << n
      Thaum::TreeView::PENDING
    })
  end

  def press(key) = @tree.on_key(Thaum::KeyEvent.new(key: key))

  def kids(*labels) = labels.map { |l| Node.new(label: l, children: []) }

  def rows_text(height: HEIGHT)
    @tree.render(canvas: canvas(height: height), theme: theme)
    (0...height).map { |y| buffer.row_text(y: y).rstrip }
  end

  def capture
    emitted = []
    @tree.define_singleton_method(:emit) { |e| emitted << e }
    emitted
  end

  # --- expanding into a pending load ---

  def test_pending_expand_opens_the_node_and_marks_it_loading
    emitted = capture
    press(:right)

    assert_equal [@remote], @requests
    assert @tree.expanded?(@remote)
    assert @tree.loading?(@remote)
    assert_nil @remote.children
    assert_equal [Thaum::TreeView::ToggledEvent.new(node: @remote, expanded: true)], emitted
  end

  def test_pending_node_shows_a_dim_placeholder_row
    press(:right)

    assert_equal ["▾ remote", "└── … loading", "  after"], rows_text.first(3)
    assert_equal theme.dim, buffer.cell(x: 4, y: 1).style.fg
    refute buffer.cell(x: 4, y: 1).style.highlight
  end

  def test_the_placeholder_is_not_a_visible_node
    press(:right)
    assert_equal [@remote, @after], @tree.visible_nodes
  end

  def test_down_and_up_step_over_the_placeholder
    press(:right)
    press(:down)
    assert_same @after, @tree.current
    press(:up)
    assert_same @remote, @tree.current
  end

  def test_end_lands_on_the_last_node_not_the_placeholder
    first = Node.new(label: "first", children: [])
    @tree = Thaum::TreeView.new(roots: [first, @remote], children_for: ->(_) { Thaum::TreeView::PENDING })
    @tree.expand(@remote)
    press(:end)
    assert_same @remote, @tree.current
  end

  def test_right_on_a_loading_node_does_nothing
    press(:right)
    press(:right)

    assert_same @remote, @tree.current
    assert_equal 1, @requests.size
  end

  def test_click_on_the_placeholder_is_ignored
    press(:right)
    press(:down)
    rows_text
    @tree.on_mouse(Thaum::MouseEvent.new(button: :left, action: :press, x: 4, y: 1, abs_x: 4, abs_y: 1))
    assert_same @after, @tree.current
  end

  def test_the_placeholder_counts_when_scrolling
    press(:right)
    press(:down)
    assert_equal ["└── … loading", "  after"], rows_text(height: 2)
  end

  def test_reexpanding_while_loading_does_not_fetch_again
    press(:right)
    press(:left)
    refute @tree.expanded?(@remote)
    assert @tree.loading?(@remote)

    press(:right)
    assert @tree.expanded?(@remote)
    assert_equal 1, @requests.size
    assert_includes rows_text, "└── … loading"
  end

  # --- loaded ---

  def test_loaded_replaces_the_placeholder_with_the_children
    press(:right)
    assert @tree.loaded(@remote, kids("a", "b"))

    refute @tree.loading?(@remote)
    assert @tree.expanded?(@remote)
    assert_equal %w[remote a b after], @tree.visible_nodes.map(&:label)
    refute_includes rows_text, "└── … loading"
  end

  # Rows already built while the node was loading (a render, a keypress)
  # must not hide the children that arrive later.
  def test_loaded_children_replace_rows_built_while_loading
    press(:right)
    assert_equal [@remote, @after], @tree.visible_nodes
    rows_text

    @tree.loaded(@remote, kids("a"))
    assert_equal %w[remote a after], @tree.visible_nodes.map(&:label)
    assert_equal ["▾ remote", "└── a", "  after"], rows_text.first(3)
  end

  def test_load_failed_removes_the_placeholder_from_rows_built_while_loading
    press(:right)
    assert_includes rows_text, "└── … loading"

    @tree.load_failed(@remote)
    refute_includes rows_text, "└── … loading"
  end

  def test_loaded_requests_a_render
    press(:right)
    redraws = 0
    @tree.define_singleton_method(:request_redraw) { redraws += 1 }
    @tree.loaded(@remote, kids("a"))
    assert_equal 1, redraws
  end

  def test_loaded_after_a_collapse_keeps_the_node_collapsed
    press(:right)
    press(:left)
    @tree.loaded(@remote, kids("a"))

    refute @tree.expanded?(@remote)
    assert_equal %w[a], @remote.children.map(&:label)
    assert_equal [@remote, @after], @tree.visible_nodes
  end

  def test_loaded_empty_makes_the_node_a_leaf
    press(:right)
    @tree.loaded(@remote, [])

    refute @tree.expanded?(@remote)
    refute @tree.expandable?(@remote)
  end

  def test_loaded_for_a_node_that_is_not_loading_is_ignored
    redraws = 0
    @tree.define_singleton_method(:request_redraw) { redraws += 1 }

    refute @tree.loaded(@remote, kids("a"))
    assert_nil @remote.children
    refute @tree.loaded(Node.new(label: "stranger"), kids("a"))
    assert_equal 0, redraws
  end

  def test_a_second_result_for_the_same_load_is_ignored
    press(:right)
    @tree.loaded(@remote, kids("a"))
    refute @tree.loaded(@remote, kids("x", "y"))
    assert_equal %w[a], @remote.children.map(&:label)
  end

  # A load that started before roots= replaced the node must not write into
  # the detached node, or expand anything.
  def test_a_result_for_a_node_replaced_by_roots_is_dropped
    press(:right)
    @tree.roots = [@after]

    refute @tree.loaded(@remote, kids("a"))
    refute @tree.loading?(@remote)
    assert_nil @remote.children
    assert_equal [@after], @tree.visible_nodes
  end

  def test_a_load_survives_roots_that_keep_its_node
    press(:right)
    @tree.roots = [@remote]

    assert @tree.loading?(@remote)
    assert @tree.loaded(@remote, kids("a"))
    assert_equal %w[remote], @tree.visible_nodes.map(&:label), "roots= carries expansion only to loaded nodes"
  end

  def test_with_key_a_matching_new_node_does_not_take_the_old_result
    @tree = Thaum::TreeView.new(roots: [@remote], key: :label.to_proc, children_for: lambda { |n|
      @requests << n
      Thaum::TreeView::PENDING
    })
    press(:right)
    fresh = Node.new(label: "remote")
    @tree.roots = [fresh]

    refute @tree.loaded(@remote, kids("a"))
    assert_nil fresh.children
    refute @tree.loading?(fresh)
  end

  # Copilot on #66: a pending node removed by roots= and put back as the same
  # object must not get a second request whose result races the first.
  def test_a_node_removed_and_reinserted_while_loading_keeps_its_one_request
    press(:right)
    @tree.roots = [@after]
    @tree.roots = [@remote, @after]
    @tree.expand(@remote)

    assert_equal [@remote], @requests, "no second fetch while the first is in flight"
    assert @tree.loaded(@remote, kids("a"))
    assert_equal %w[a], @remote.children.map(&:label)
  end

  # Navigation must not scan the rows for the cursor on every keypress.
  def test_moving_the_cursor_does_not_scan_the_rows
    many  = Array.new(2_000) { |i| Node.new(label: "n#{i}", children: []) }
    t     = Thaum::TreeView.new(roots: many)
    calls = 0
    many.each do |n|
      n.define_singleton_method(:equal?) do |other|
        calls += 1
        super(other)
      end
    end
    t.current = many[1_500]
    t.visible_nodes # build the row cache
    calls = 0 # current= walks the tree once; count only the keypresses

    10.times { t.on_key(Thaum::KeyEvent.new(key: :down)) }
    assert_same many[1_510], t.current
    assert_operator calls, :<, 100
  end

  # The guard holds even when the node leaves without roots= (roots mutated
  # in place).
  def test_loaded_for_a_node_no_longer_in_the_tree_is_dropped
    press(:right)
    @tree.roots.delete(@remote)
    @tree.invalidate_rows

    refute @tree.loaded(@remote, kids("a"))
    assert_nil @remote.children
    refute @tree.loading?(@remote)
  end

  # --- load_failed ---

  def test_load_failed_collapses_and_leaves_the_node_unloaded
    press(:right)
    redraws = 0
    @tree.define_singleton_method(:request_redraw) { redraws += 1 }

    assert @tree.load_failed(@remote)
    refute @tree.loading?(@remote)
    refute @tree.expanded?(@remote)
    assert_nil @remote.children
    assert @tree.expandable?(@remote)
    assert_equal 1, redraws
  end

  def test_the_next_expand_after_a_failure_fetches_again
    press(:right)
    @tree.load_failed(@remote)
    press(:right)

    assert_equal [@remote, @remote], @requests
    assert @tree.loading?(@remote)
  end

  def test_load_failed_for_a_node_that_is_not_loading_is_ignored
    refute @tree.load_failed(@remote)
    press(:right)
    @tree.loaded(@remote, kids("a"))
    refute @tree.load_failed(@remote)
    assert @tree.expanded?(@remote)
  end

  # --- mixing with synchronous loads ---

  def test_a_loader_can_answer_some_nodes_synchronously
    local = Node.new(label: "local")
    t = Thaum::TreeView.new(roots: [local, @remote], children_for: lambda { |n|
      n.equal?(local) ? kids("x") : Thaum::TreeView::PENDING
    })
    t.expand(local)
    t.expand(@remote)

    refute t.loading?(local)
    assert t.loading?(@remote)
    assert_equal %w[local x remote], t.visible_nodes.map(&:label)
  end
end
