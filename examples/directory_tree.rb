# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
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

    kind = if stat.directory? then :directory
           elsif stat.file? then :file
           else :special
           end
    note = "no access" if kind == :directory && !(File.readable?(path) && File.executable?(path))
    Entry.new(name: name, path: path, kind: kind, target: nil, note: note)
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
