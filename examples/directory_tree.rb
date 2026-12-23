# frozen_string_literal: true

# Usage: bundle exec ruby examples/directory_tree.rb [--ascii] [--follow-links] [DIR]
#
# Demonstrates a filesystem tree on Thaum::TreeView's background loading: each
# directory is listed by a Thaum::Action the first time it is opened, with a
# "… loading" row until the listing arrives. DIR defaults to the current
# directory. Directories come first, then files, each sorted by name.
#
# Real filesystems misbehave, and each case shows up in its row instead of
# raising: an unreadable directory says "permission denied" when opened, a
# broken symlink shows its target and why, a symlinked directory is shown but
# not opened (--follow-links opens it, and marks a link back to a directory
# above it as a loop), a directory deleted since it was listed is marked
# "(gone)", a huge directory shows its first 1,000 entries and how many it
# left out, a listing that never answers times out, and a name that isn't
# valid UTF-8 is drawn with U+FFFD in place of the bad bytes.
#
# Icons are emoji when the locale says UTF-8, and ls-style letters otherwise
# (or with --ascii). TreeView's own guides and ▸/▾ are always Unicode.
#
# Read-only: nothing here writes, renames or deletes anything on disk.
#
# Keys: ↑/↓ move   →/← open/close   .  hidden files   r  read again   esc/q quit

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "optparse"
require "thaum"

# Lists one directory, in a form the tree can show without touching the disk
# again. Plain Ruby, no Thaum: it runs on the Action's background thread, and
# test/directory_tree/test_directory_reader.rb tests it against temp dirs.
#
# It never raises for a filesystem reason. A directory it can't list comes
# back as a Listing with an error, and an entry it can't inspect as an Entry
# with a note. It only reads: nothing here writes, renames or deletes.
class DirectoryReader
  # name: the raw name, which may not be valid UTF-8 (see display).
  # kind: :directory, :file, :special (a fifo, socket or device), :link (to a
  #   file), :link_directory (to a directory, not followed), :broken_link,
  #   :loop (a followed link back to a directory above it) or :unknown (it
  #   couldn't be inspected).
  # target: what a symlink points at, as written in the link.
  # note: why it looks odd, for the row ("no access", "symlink loop", ...).
  Entry = Data.define(:name, :path, :kind, :target, :note) do
    def directory? = kind == :directory
    def hidden? = name.start_with?(".")
  end

  # kind: :denied (no permission), :gone (it vanished, or is no longer a
  # directory) or :failed (anything else the OS refused).
  Problem = Data.define(:kind, :message)

  # omitted: how many entries were left out by the limit.
  # real: the directory's real path (symlinks resolved), so the caller can
  #   pass it back as an ancestor when following links.
  Listing = Data.define(:entries, :omitted, :error, :real)

  DIRECTORY_KINDS = %i[directory link_directory loop].freeze
  NO_ACCESS       = "no access" # the note on a directory this user can't list
  DENIED          = [Errno::EACCES, Errno::EPERM].freeze
  GONE            = [Errno::ENOENT, Errno::ENOTDIR].freeze

  # A name as valid UTF-8 for drawing. Linux allows any bytes but "/" and NUL
  # in a name, and Ruby can't downcase or concatenate a string that isn't
  # valid UTF-8, so keep the raw name for the disk and show this one.
  def self.display(name) = name.dup.force_encoding(Encoding::UTF_8).scrub("\uFFFD")

  # Directories (and links to them) first, then everything else, each by
  # name ignoring case.
  def self.sort(entries)
    entries.sort_by { |e| [DIRECTORY_KINDS.include?(e.kind) ? 0 : 1, display(e.name).downcase, e.name.b] }
  end

  def self.visible(entries, show_hidden:) = show_hidden ? entries : entries.reject(&:hidden?)

  # limit: the most entries one listing keeps. A directory of 100,000 files
  # would otherwise cost a stat each and 100,000 rows.
  # follow_links: list a symlinked directory's contents. Off by default, so a
  # link loop can't be walked at all; on, a link back to an ancestor is a :loop.
  def initialize(limit: 1_000, follow_links: false)
    @limit        = limit
    @follow_links = follow_links
  end

  # ancestors: the real paths of the directories above dir, outermost first
  # (each Listing's real); used only to spot loops when following links.
  def list(dir, ancestors: [])
    names   = Dir.children(dir)
    real    = File.realpath(dir)
    omitted = [names.length - @limit, 0].max
    # Over the limit, keep the first names by name alone, before any stat:
    # finding the directories among them all would mean a stat per entry.
    names = names.min_by(@limit) { |n| [self.class.display(n).downcase, n.b] } if omitted.positive?
    loops = ancestors + [real]
    entries = names.filter_map { |name| entry(File.join(dir, name), name, loops) }
    Listing.new(entries: self.class.sort(entries), omitted: omitted, error: nil, real: real)
  rescue SystemCallError => e
    Listing.new(entries: [], omitted: 0, error: problem(e), real: nil)
  end

  private

  def problem(error)
    kind = case error
           when *DENIED then :denied
           when *GONE   then :gone
           else              :failed
           end
    Problem.new(kind: kind, message: reason(error))
  end

  # "Permission denied" from "Permission denied @ dir_initialize - /path".
  def reason(error) = error.message.sub(/ @ .*/m, "")

  # nil when the entry vanished after the directory was read.
  def entry(path, name, loops)
    stat = File.lstat(path)
    return link(path, name, loops) if stat.symlink?

    unless stat.directory?
      return Entry.new(name: name, path: path, kind: stat.file? ? :file : :special, target: nil,
                       note: nil)
    end

    note = NO_ACCESS unless File.readable?(path) && File.executable?(path)
    Entry.new(name: name, path: path, kind: :directory, target: nil, note: note)
  rescue *GONE
    nil
  rescue SystemCallError => e
    Entry.new(name: name, path: path, kind: :unknown, target: nil, note: reason(e).downcase)
  end

  def link(path, name, loops)
    target = File.readlink(path)
    kind, note = link_kind(path, loops)
    Entry.new(name: name, path: path, kind: kind, target: target, note: note)
  end

  def link_kind(path, loops)
    return [:link, nil] unless File.stat(path).directory?
    return [:link_directory, nil] unless @follow_links
    return [:loop, "loops back"] if loops.include?(File.realpath(path))

    [:directory, nil]
  rescue Errno::ELOOP
    [:broken_link, "symlink loop"]
  rescue SystemCallError => e
    [:broken_link, reason(e).downcase]
  end
end

# Background work: lists one directory and reports back with an event. It
# never touches the tree; the App hands the result over on the main loop.
class DirectoryLister
  include Thaum::Action

  # request: whatever the App passed in, handed back so it can tell a current
  # answer from a stale one.
  Listed = Thaum::Event.define(:node, :request, :listing)
  Failed = Thaum::Event.define(:node, :request, :message)

  def list(node, request, reader, ancestors)
    emit Listed.new(node: node, request: request, listing: reader.list(request.path, ancestors: ancestors))
  rescue StandardError => e
    # DirectoryReader doesn't raise for the filesystem's reasons, so this is
    # a bug. Report it anyway: without it the directory would stay "loading".
    emit Failed.new(node: node, request: request, message: "#{e.class}: #{e.message}")
  end
end

# The text of each row: an icon, the name, and why it looks odd. Emoji with
# Emoji_Presentation are two columns wide in every terminal that draws them;
# where that can't be trusted, ls-style letters stand in.
class DirectoryLabels
  ICONS = {
    directory: %w[📁 d], locked: %w[🔒 x], file: %w[📄 -], special: %w[🔌 s],
    link: %w[🔗 l], link_directory: %w[🔗 l], broken_link: %w[💔 !], loop: %w[🔁 @],
    unknown: %w[❔ ?], problem: %w[⛔ !]
  }.freeze

  def initialize(unicode:)
    @column = unicode ? 0 : 1
    @arrow  = unicode ? "→" : "->"
    @more   = unicode ? "…" : "..."
  end

  def entry(entry)
    name  = DirectoryReader.display(entry.name)
    name += "/" if DirectoryReader::DIRECTORY_KINDS.include?(entry.kind) && !name.end_with?("/")
    text  = "#{icon(entry)} #{name}"
    text += " #{@arrow} #{DirectoryReader.display(entry.target)}" if entry.target
    text += "  (#{entry.note})" if entry.note
    text
  end

  def problem(message) = "#{ICONS[:problem][@column]} #{message}"
  def omitted(count) = "#{@more} #{count.to_s.gsub(/\B(?=(\d{3})+\z)/, ',')} more not shown"
  def hidden(count) = "#{@more} #{count} hidden (. shows them)"

  private

  def icon(entry)
    kind = entry.kind == :directory && entry.note == DirectoryReader::NO_ACCESS ? :locked : entry.kind
    ICONS.fetch(kind)[@column]
  end
end

# One line: the selected path, then the latest message. When it doesn't fit,
# the start of the path is cut, since the end is the part that matters.
class DirectoryStatus
  include Thaum::Sigil

  rerenders_on :path, :message

  def initialize
    @path    = ""
    @message = nil
  end

  def focusable? = false

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bar_bg)
    text = [path, message].compact.join("   ")
    canvas.text(content: " #{tail(text, canvas.width - 1)}", fg: theme.bar_fg, bg: theme.bar_bg)
  end

  private

  def tail(text, width)
    return text if Thaum.display_width(text) <= width

    clusters = text.each_grapheme_cluster.to_a
    clusters.shift while clusters.any? && Thaum.display_width("…#{clusters.join}") > width
    "…#{clusters.join}"
  end
end

class DirectoryTreeApp
  include Thaum::App

  LOAD_TIMEOUT = 10 # seconds before a listing that hasn't answered gives up

  # A listing in flight. A new Request for a node replaces the old one, and an
  # answer is used only if it carries the node's current Request: that is how
  # a late answer, after a timeout or a newer read, is told apart.
  Request = Data.define(:path, :reload)

  # Exact matching: Ctrl-Q or Alt-R is not "q" or "r".
  key_mapping [:escape, "q"] => :quit,
              "."            => :toggle_hidden,
              "r"            => :reload

  # Action results arrive here, on the main loop, where the tree may change.
  event_mapping DirectoryLister::Listed => :listed,
                DirectoryLister::Failed => :failed,
                # TreeView's SelectedEvent and ToggledEvent: nothing to do;
                # acknowledging them silences the unhandled-event warning.
                Thaum::TreeView::SelectedEvent => :ignore_event,
                Thaum::TreeView::ToggledEvent  => :ignore_event

  attr_reader :tree

  # A UTF-8 locale, outside the Linux console (whose font has no emoji).
  def self.unicode_terminal?(env = ENV)
    locale = env.values_at("LC_ALL", "LC_CTYPE", "LANG").find { |v| v && !v.empty? }
    locale.to_s.match?(/utf-?8/i) && env["TERM"] != "linux"
  end

  def initialize(dir, unicode: self.class.unicode_terminal?, follow_links: false, limit: 1_000,
                 load_timeout: LOAD_TIMEOUT)
    @reader      = DirectoryReader.new(limit: limit, follow_links: follow_links)
    @labels      = DirectoryLabels.new(unicode: unicode)
    @timeout     = load_timeout
    @show_hidden = false
    @all         = {}.compare_by_identity # directory Node => all its child Nodes, hidden ones too
    @parent      = {}.compare_by_identity # child Node => its directory Node
    @real        = {}.compare_by_identity # directory Node => real paths from the root down to it
    @requests    = {}.compare_by_identity # directory Node => its Request in flight
    @hidden_rows = {}.compare_by_identity # directory Node => its "N hidden" row
    @tree        = Thaum::TreeView.new(roots: [directory_node(File.expand_path(dir))],
                                       children_for: method(:start_listing), scrollbar: true)
    @status      = DirectoryStatus.new
    @hints       = Thaum::StatusBar.new(segments: hints)
  end

  def on_mount
    focus(@tree)
    @tree.expand(@tree.roots.first)
  end

  # TreeView has no event for a cursor that moved, so the status line catches
  # up on each tick.
  def on_tick(_event) = show_selection

  def partition
    vertical do
      region(height: :fill) { @tree }
      region(height: 1)     { @status }
      region(height: 1)     { @hints }
    end
  end

  private

  # --- Loading -------------------------------------------------------------

  # TreeView's children_for: start a listing and answer later.
  def start_listing(node)
    request(node, reload: false)
    Thaum::TreeView::PENDING
  end

  def request(node, reload:)
    req = Request.new(path: node.value.path, reload: reload)
    @requests[node] = req
    ancestors = @parent[node] ? @real.fetch(@parent[node], []) : []
    DirectoryLister.list(node, req, @reader, ancestors)
    # There is no way to cancel an Action, so a listing that hangs (a dead
    # network mount) keeps its pool thread; this only frees the tree.
    after(@timeout) { give_up(node, req) }
  end

  # Whether req is still the one the node is waiting for; clears it if so.
  def current?(node, req)
    return false unless @requests[node].equal?(req)

    @requests.delete(node)
    true
  end

  def listed(event)
    node = event.node
    req = event.request
    listing = event.listing
    return unless current?(node, req)
    return vanished(node) if listing.error&.kind == :gone

    @real[node] = @real.fetch(@parent[node], []) + [listing.real] if listing.real
    node.label = @labels.entry(node.value) # drop a "(gone)" or "(timed out)"
    kids = children(node, listing)
    say(nil) if req.reload
    req.reload ? replace_children(node, kids) : apply_load(node, kids)
    show_selection
  end

  def failed(event)
    node = event.node
    req = event.request
    return unless current?(node, req)

    @tree.load_failed(node) unless req.reload
    say(event.message)
  end

  def give_up(node, req)
    return unless current?(node, req)

    unless req.reload
      mark(node, "timed out")
      @tree.load_failed(node) # the next open tries again
    end
    say("timed out after #{@timeout}s")
  end

  # Deleted, or replaced by a file, since it was listed.
  def vanished(node)
    mark(node, "gone")
    if @tree.loading?(node)
      @tree.load_failed(node)
    else
      @tree.collapse(node)
      drop_descendants(node) # its row stays, so r on it reads its parent again
      node.children = nil
      @tree.invalidate_rows
    end
    say("gone since it was listed")
  end

  def apply_load(node, kids)
    @all[node] = kids
    return if @tree.loaded(node, shown_children(node))
    return drop_subtree(node) unless kept?(node) # it left the tree for good

    # Hidden meanwhile: TreeView dropped the result, but the Node will be
    # shown again, so it takes its children now.
    node.children = shown_children(node)
    @tree.collapse(node) if node.children.empty?
  end

  # Whether node is still one of its directory's entries, shown or not.
  def kept?(node)
    parent = @parent[node] or return false
    @all.fetch(parent, []).any? { |kid| kid.equal?(node) }
  end

  # A reload keeps the Nodes of entries that are still there, so whatever was
  # open under them stays open.
  def replace_children(node, kids)
    notes, entries = @all.fetch(node, []).partition { |n| n.value.nil? }
    old = entries.to_h { |n| [reuse_key(n), n] }
    kids = kids.map do |kid|
      kept = kid.value && old.delete(reuse_key(kid)) or next kid
      drop_subtree(kid)
      kept.value = kid.value
      kept.label = kid.label
      kept
    end
    (old.values + notes).each { |gone| drop_subtree(gone) }
    @all[node] = kids
    node.children = shown_children(node)
    @tree.collapse(node) if node.children.empty? # an open node with no rows confuses Right
    @tree.invalidate_rows
  end

  # A link pointed somewhere else is a different directory.
  def reuse_key(node) = [node.value.name, node.value.kind, node.value.target]

  # The Nodes for a listing: one per entry, then a note row for whatever the
  # listing couldn't show.
  def children(node, listing)
    return [note_node(@labels.problem(listing.error.message.downcase), node)] if listing.error

    kids = listing.entries.map { |entry| entry_node(entry, node) }
    kids << note_node(@labels.omitted(listing.omitted), node) if listing.omitted.positive?
    kids
  end

  # All of a directory's children, or only those not hidden. A directory
  # whose children are all hidden gets a row saying so, rather than looking
  # empty.
  def shown_children(node)
    all = @all.fetch(node)
    return all if @show_hidden

    shown = all.reject { |kid| kid.value&.hidden? }
    return shown unless shown.empty? && all.any?

    row = @hidden_rows[node] ||= note_node("", node)
    row.label = @labels.hidden(all.length)
    [row]
  end

  def toggle_hidden
    @show_hidden = !@show_hidden
    # Nodes changed in place, so the tree is told to rebuild its rows; if the
    # cursor was on a hidden entry, it moves to the entry's directory.
    @all.each_key { |dir| dir.children = shown_children(dir) if dir.children }
    @tree.invalidate_rows
    @hints.segments = hints
    show_selection
  end

  # Reads the selected directory again: the selection itself when it is a
  # directory that has been listed, else the directory it is in.
  def reload
    node = @tree.current or return
    node = @parent[node] unless @all.key?(node)
    return unless node
    return say("still loading") if @tree.loading?(node)

    say("reading again")
    request(node, reload: true)
  end

  # --- Nodes ---------------------------------------------------------------

  def directory_node(path)
    entry = DirectoryReader::Entry.new(name: path, path: path, kind: :directory, target: nil, note: nil)
    Thaum::TreeView::Node.new(label: @labels.entry(entry), children: nil, value: entry)
  end

  # Only a directory gets nil children, which TreeView takes as "list it on
  # open"; everything else is a leaf.
  def entry_node(entry, parent)
    node = Thaum::TreeView::Node.new(label: @labels.entry(entry), children: entry.directory? ? nil : [], value: entry)
    @parent[node] = parent
    node
  end

  # A row that isn't an entry: a problem, or entries left out or hidden.
  def note_node(label, parent)
    node = Thaum::TreeView::Node.new(label: label, children: [], value: nil)
    @parent[node] = parent
    node
  end

  def mark(node, note) = node.label = @labels.entry(node.value.with(note: note))

  # Drops what is kept for node's subtree, once it has left the tree.
  def drop_subtree(node)
    drop_descendants(node)
    @parent.delete(node)
  end

  # Drops what is kept below node, which itself stays in the tree.
  def drop_descendants(node)
    @all.delete(node).to_a.each { |kid| drop_subtree(kid) }
    @hidden_rows.delete(node)&.then { |row| @parent.delete(row) }
    @real.delete(node)
    @requests.delete(node)
  end

  # --- Status --------------------------------------------------------------

  # The selected path (a note row's directory), and the latest message
  # until the selection moves.
  def show_selection
    node = @tree.current
    path = DirectoryReader.display((node&.value || @parent[node]&.value)&.path.to_s)
    @status.message = nil unless path == @status.path
    @status.path = path
  end

  # Catches the path up first, so the next tick doesn't take the message for
  # one about a selection that has since moved.
  def say(message)
    show_selection
    @status.message = message
  end

  def hints
    hidden = @show_hidden ? "shown" : "hidden"
    [" ↑/↓ move", "→/← open/close", ". dotfiles #{hidden}", "r read again", "esc quits"]
  end
end

if __FILE__ == $PROGRAM_NAME
  options = { follow_links: false }
  OptionParser.new do |o|
    o.banner = "Usage: #{$PROGRAM_NAME} [--ascii] [--follow-links] [DIR]"
    o.on("--ascii", "draw icons as ls-style letters") { options[:unicode] = false }
    o.on("--follow-links", "open symlinked directories") { options[:follow_links] = true }
  end.parse!
  dir = ARGV.first || Dir.pwd
  abort "#{$PROGRAM_NAME}: #{dir}: not a directory" unless File.directory?(dir)

  Thaum.run(DirectoryTreeApp.new(dir, **options))
end
