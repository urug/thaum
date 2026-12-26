# frozen_string_literal: true

require_relative "tree_view/carry_over"
require_relative "tree_view/loading"
require_relative "tree_view/placement"
require_relative "tree_view/scrolling"

module Thaum
  # An expand/collapse tree of Nodes, drawn with box-drawing guides.
  #
  #   roots = TreeView.from_hash("src" => { "app.rb" => nil }, "README" => nil)
  #   TreeView.new(roots: roots)
  #
  # A Node's `children` is an Array (`[]` is a leaf) or nil, meaning not
  # loaded yet. With `children_for:` a nil-children node is expandable, and
  # the callable is asked for its children on first expand; without one it is
  # a leaf. A loader that raises is reported and leaves the node unloaded, so
  # the next expand tries again.
  #
  # For a slow source, the loader can start a Thaum::Action and return
  # PENDING. The node opens with a dim "… loading" row under it, which the
  # cursor skips. When the Action's result event reaches the App's on_event,
  # call loaded(node, kids), or load_failed(node) to leave it unloaded so the
  # next expand fetches again:
  #
  #   tree = TreeView.new(roots:, children_for: lambda { |node|
  #     Lister.list(node)    # an Action: emits Lister::Listed or Lister::Failed
  #     TreeView::PENDING
  #   })
  #
  #   def on_event(event)
  #     case event
  #     when Lister::Listed then @tree.loaded(event.node, event.kids)
  #     when Lister::Failed then @tree.load_failed(event.node)
  #     end
  #   end
  #
  # Expanding a node that is already loading does not call the loader again,
  # and collapsing it doesn't cancel the load: the children are kept and it
  # stays collapsed. A result for a node that isn't loading (already answered,
  # never asked, or no longer in the tree after roots=) is ignored. The Action
  # must rescue its own errors and emit a failure, or the node stays loading.
  # Like LogView#append, loaded and load_failed are not thread-safe: call them
  # from on_event on the main loop, never from inside the Action's background
  # method.
  #
  # The visible rows are cached. Expanding, collapsing and setting `current`
  # refresh them; after changing Nodes in place (adding or removing children,
  # reordering roots), call `invalidate_rows`. If that removed the cursor's
  # Node, the cursor is on its nearest ancestor still in the tree, else on
  # the first root (nil once the tree is empty). It stays there once a key, a
  # click, expand, collapse or roots= acts on it; until then, putting the Node
  # back brings the cursor back to it. A frame never decides which.
  #
  # `roots=` replaces the whole tree, keeping expansion and the cursor on the
  # same Node objects, or with `key:` on new Nodes whose key matches.
  #
  # Up/Down/Home/End/PageUp/PageDown move. Right expands a branch, or steps
  # into its first child if already open. Left collapses, or jumps to the
  # parent. Enter toggles a branch and emits SelectedEvent on a leaf. A click
  # selects a row; a click on the ▸/▾ glyph also toggles it. The wheel scrolls
  # the viewport, as in ScrollView; the next key brings the cursor back.
  # scrollbar: true draws a vertical Scrollbar in the last column, which
  # scrolls the same way.
  class TreeView
    include Sigil
    include Loading
    include Placement
    include Scrolling

    Node = Struct.new(:label, :children, :value, keyword_init: true)

    # path: the Nodes from the root down to node.
    SelectedEvent = Thaum::Event.define(:node, :path)
    ToggledEvent  = Thaum::Event.define(:node, :expanded)

    # guides: for each ancestor level below the roots, whether its │ continues.
    # node is nil for the placeholder under a node that is loading.
    Row = Data.define(:node, :depth, :guides, :last)

    PAGE_STEP  = 10
    WHEEL_STEP = ScrollView::WHEEL_STEP

    # Nodes from nested Hashes: a Hash value is a branch, nil a leaf, and an
    # Array a list of leaf labels (or further Hashes).
    def self.from_hash(tree)
      case tree
      when Hash  then tree.map { |label, kids| Node.new(label: label, children: from_hash(kids)) }
      when Array then tree.flat_map { |e| e.is_a?(Hash) ? from_hash(e) : [Node.new(label: e, children: [])] }
      else []
      end
    end

    attr_reader :roots, :offset

    # key: a callable from Node to a value (its value, a path) that roots=
    # uses to match old nodes to new ones. Without it, matching is by identity.
    def initialize(roots:, children_for: nil, key: nil, scrollbar: false)
      @roots        = roots
      @children_for = children_for
      @key          = key
      @expanded     = Set.new.compare_by_identity
      @offset       = 0
      @height       = 0
      @follow       = true
      @bars         = Scrollbar.bars_for(scrollbar, owner: "TreeView", allowed: [:vertical])
      place_on_path([roots.first].compact)
    end

    # The cursor's Node in the rows as they are now (see invalidate_rows).
    # Worked out on every read and never stored: only input moves @current.
    def current = row_cache.cursor_on(@current, shown_path: placed_path)

    # Index of the cursor among the visible rows.
    def cursor = row_cache.index(current) || 0

    def visible_nodes = node_rows.map(&:node)

    # Drop the cached rows so the next read rebuilds them from the Nodes, and
    # ask for a frame. Call it after changing Nodes in place. Internally,
    # anything that changes @expanded, or the children of an expanded Node,
    # must call it too: the cache reads both.
    def invalidate_rows
      @row_cache = nil
      request_redraw
    end

    def expanded?(node) = @expanded.include?(node)

    def expandable?(node)
      node.children.nil? ? !@children_for.nil? : node.children.any?
    end

    # Move the cursor to node, expanding its ancestors so it is visible.
    def current=(node)
      path = path_of(node) or raise ArgumentError, "node is not in this tree"
      path[0...-1].each { |ancestor| @expanded << ancestor }
      place_on_path(path)
      @follow = true
      invalidate_rows
    end

    # Replace the whole tree. Expanded state and the cursor carry over to
    # nodes of the new tree (see CarryOver): the same Node objects, or with
    # key: the nodes whose key matches.
    def roots=(new_roots)
      kept      = CarryOver.call(new_roots: new_roots, expanded: @expanded, current: current, key: @key)
      @roots    = new_roots
      @expanded = kept.expanded
      invalidate_rows
      place(kept.current)
      @offset = @offset.clamp(0, [visible_rows.length - @height, 0].max)
      @follow = true
    end

    # Programmatic expand/collapse; neither emits ToggledEvent. Each returns
    # whether it changed anything.
    def expand(node)
      return false if expanded?(node) || !expandable?(node)

      settle
      state = load(node)
      return false if state == :failed

      if state == :loaded && node.children.empty?
        request_redraw # a node that loaded empty is now a leaf: its glyph changes
        return false
      end

      @expanded << node
      invalidate_rows
      true
    end

    def collapse(node)
      return false unless expanded?(node)

      settle
      place_on(node) # a cursor inside it would be hidden
      @expanded.delete(node)
      invalidate_rows
      true
    end

    def on_key(event)
      settle
      @follow_was = @follow
      @follow = true
      case event.key
      when :up        then move(-1, event)
      when :down      then move(1, event)
      when :page_up   then move(-PAGE_STEP)
      when :page_down then move(PAGE_STEP)
      when :home      then move_to(0)
      when :end       then move_to(node_rows.length - 1)
      when :right     then expand_or_step_in(event)
      when :left      then collapse_or_step_out(event)
      when :enter     then activate
      else                 emit event
      end
    end

    def on_mouse(event)
      return if @bars.any? { |_, bar| bar.on_mouse(event, extent: extent) { |at| scroll_by(at - @offset) } }

      case event.button
      when :wheel_up   then scroll_by(-WHEEL_STEP)
      when :wheel_down then scroll_by(WHEEL_STEP)
      else
        return emit(event) unless event.action == :press && event.button == :left

        click(event)
      end
    end

    def render(canvas:, theme:)
      full   = canvas
      canvas = Scrollbar.content_canvas(full, @bars)
      # Drawn in an overlay, it lands over whatever was underneath, so clear
      # its highlight too.
      canvas.fill(fg: theme.fg, bg: theme.bg, highlight: false)
      rows    = visible_rows
      at      = current
      @height = canvas.height
      scroll_into_view(rows)

      canvas.height.times do |y|
        row  = rows[@offset + y] or break
        line = canvas.row(y) or break
        draw_row(line: line, row: row, theme: theme, selected: row.node&.equal?(at))
      end
      Scrollbar.render_bars(@bars, canvas: full, theme: theme) { extent }
    end

    private

    def row_cache = @row_cache ||= Rows.new(roots: roots, expanded: @expanded, loading: loading_nodes)

    def visible_rows = row_cache.list

    # The rows the cursor can land on: every row but loading placeholders.
    def node_rows = row_cache.node_rows

    # Nodes from a root down to target, searching only loaded children.
    def path_of(target, nodes = roots, trail = [])
      nodes.each do |node|
        here = trail + [node]
        return here if node.equal?(target)

        found = node.children && path_of(target, node.children, here)
        return found if found
      end
      nil
    end

    # Moves delta rows, stopping at the first and last. Given the arrow
    # key's event, an unmodified arrow that can't move (first or last row,
    # or an empty tree) is passed on instead.
    def move(delta, arrow = nil)
      target = (row_cache.node_index(current) || 0) + delta
      return pass_on(arrow) if arrow && edge?(arrow, !target.between?(0, node_rows.length - 1))

      move_to(target.clamp(0, [node_rows.length - 1, 0].max))
    end

    # An unmodified arrow with nowhere further to go is passed on.
    def edge?(event, at_edge) = at_edge && FocusMove.arrow?(event)

    def move_to(index)
      row = node_rows[index] or return
      place(row.node)
    end

    # Right expands, or steps into the first child of an open node. On a
    # node that isn't expandable (a leaf) there's nothing to do, so an
    # unmodified Right is passed on. A node whose children are still to be
    # loaded is expandable, not a leaf.
    def expand_or_step_in(event)
      node = current or return pass_on(event)
      if expanded?(node)
        place(node.children.first) if node.children&.any? # nil while loading
      elsif expandable?(node)
        user_toggle(node)
      else
        pass_on(event)
      end
    end

    # Left collapses an open node, or steps out to the parent. On a
    # collapsed top-level node there's nowhere to go, so an unmodified Left
    # is passed on.
    def collapse_or_step_out(event)
      return pass_on(event) unless current

      path = path_of(current) or return # removed in place and not yet invalidated
      return user_toggle(path.last) if expanded?(path.last)

      path.length > 1 ? place_on_path(path[0...-1]) : pass_on(event)
    end

    # Passes an edge arrow on, leaving the view where the wheel or bar put it.
    def pass_on(event) = (emit(event).tap { @follow = @follow_was } if edge?(event, true))

    def activate
      path = path_of(current) or return # none, or removed in place and not yet invalidated
      return user_toggle(path.last) if expandable?(path.last)

      emit SelectedEvent.new(node: path.last, path: path)
    end

    def user_toggle(node)
      opening = !expanded?(node)
      changed = opening ? expand(node) : collapse(node)
      emit ToggledEvent.new(node: node, expanded: opening) if changed
    end

    def click(event)
      row = visible_rows[@offset + event.y] or return
      return unless row.node # the loading placeholder

      place(row.node)
      @follow = true
      user_toggle(row.node) if event.x == glyph_column(row) && expandable?(row.node)
    end

    def glyph_column(row) = row.depth * 2

    def prefix(row)
      return "#{marker(row, leaf: ' ')} " if row.depth.zero?

      guides = row.guides.map { |open| open ? "│ " : "  " }.join
      "#{guides}#{row.last ? '└─' : '├─'}#{marker(row, leaf: '─')} "
    end

    def marker(row, leaf:)
      return leaf unless expandable?(row.node)

      expanded?(row.node) ? "▾" : "▸"
    end

    def draw_row(line:, row:, theme:, selected:)
      return draw_placeholder(line: line, row: row, theme: theme) unless row.node

      prefix = prefix(row)
      label  = Rendering::Glyphs.utf8(row.node.label.to_s)

      if selected
        line.fill(fg: theme.selection_fg, bg: theme.selection, highlight: true)
        line.text(content: prefix + label, fg: theme.selection_fg, bg: theme.selection)
      else
        line.text(content: prefix, fg: theme.dim, bg: theme.bg)
        line.text(content: label, x: Thaum.display_width(prefix), fg: theme.fg, bg: theme.bg)
      end
    end

    # The rows a tree shows, flattened in display order, and the index of the
    # first row for each Node. Built in one walk of the expanded Nodes. A
    # loading node that is expanded gets a placeholder row (node: nil);
    # node_rows and node_index leave placeholders out, for the cursor.
    class Rows
      attr_reader :list, :node_rows

      def initialize(roots:, expanded:, loading:)
        @expanded = expanded
        @loading  = loading
        list = []
        append(list: list, nodes: roots, depth: 0, guides: [])
        @list  = list.freeze
        @index = {}.compare_by_identity
        list.each_with_index { |row, i| @index[row.node] ||= i if row.node }
        @node_rows  = list.select(&:node).freeze
        @node_index = {}.compare_by_identity
        @node_rows.each_with_index { |row, i| @node_index[row.node] ||= i }
      end

      def index(node) = @index[node]

      def node_index(node) = @node_index[node]

      # Where the cursor goes in these rows: node if it has one, else the
      # nearest ancestor it had in shown_path (a path_to from older rows, used
      # only if it ends at node) that does, else the first root; nil when
      # there are no rows.
      def cursor_on(node, shown_path:)
        return node if node && @node_index.key?(node)

        path      = shown_path.to_a
        ancestors = path.last.equal?(node) ? path[0...-1] : []
        ancestors.reverse_each.find { |n| @node_index.key?(n) } || @node_rows.first&.node
      end

      # The Nodes from a root down to node's first row; empty if it has none.
      def path_to(node)
        i = @index[node] or return []
        depth = @list[i].depth
        @list[0...i].reverse_each.with_object([node]) do |row, path|
          next unless row.depth < depth

          path.unshift(row.node)
          depth = row.depth
        end
      end

      private

      def append(list:, nodes:, depth:, guides:)
        nodes.each_with_index do |node, i|
          last = i == nodes.length - 1
          list << Row.new(node: node, depth: depth, guides: guides, last: last)
          next unless @expanded.include?(node)

          child_guides = depth.zero? ? [] : guides + [!last]
          if node.children
            append(list: list, nodes: node.children, depth: depth + 1, guides: child_guides)
          elsif @loading.include?(node)
            list << Row.new(node: nil, depth: depth + 1, guides: child_guides, last: true)
          end
        end
      end
    end
    private_constant :Rows
  end
end
