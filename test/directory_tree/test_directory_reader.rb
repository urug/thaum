# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require_relative "../../examples/directory_tree"

# The listing logic behind examples/directory_tree.rb, against real temp
# directories: sorting, hidden files, and the ways a filesystem misbehaves.
class TestDirectoryReader < Minitest::Test
  def setup
    @root   = Dir.mktmpdir("thaum-dirtree")
    @reader = DirectoryReader.new
  end

  def teardown
    # Undo any chmod so the temp tree can be removed.
    Dir.glob("#{@root}/**/*", File::FNM_DOTMATCH).each do |p|
      File.chmod(0o755, p) if File.directory?(p) && !File.symlink?(p)
    end
    FileUtils.remove_entry(@root)
  end

  def mkdir(*names) = names.each { |n| FileUtils.mkdir_p(path(n)) }
  def touch(*names) = names.each { |n| File.write(path(n), "") }
  def path(name) = File.join(@root, name)
  def names(listing) = listing.entries.map(&:name)
  def entry(listing, name) = listing.entries.find { |e| e.name == name }

  def skip_if_root
    skip "permissions don't apply to root" if Process.uid.zero?
  end

  def test_directories_come_first_and_each_group_sorts_by_name_ignoring_case
    mkdir "src", "Docs"
    touch "b.txt", "A.txt", "c.txt"

    assert_equal %w[Docs src A.txt b.txt c.txt], names(@reader.list(@root))
  end

  def test_each_entry_knows_its_kind_and_full_path
    mkdir "lib"
    touch "x.rb"
    listing = @reader.list(@root)

    assert_nil listing.error
    assert_equal :directory, entry(listing, "lib").kind
    assert_equal :file, entry(listing, "x.rb").kind
    assert_equal path("x.rb"), entry(listing, "x.rb").path
  end

  def test_hidden_entries_are_listed_and_filtered_on_request
    mkdir ".git"
    touch ".env", "a"
    listing = @reader.list(@root)

    assert_equal %w[.git .env a], names(listing)
    assert_equal %w[a], DirectoryReader.visible(listing.entries, show_hidden: false).map(&:name)
    assert_equal %w[.git .env a], DirectoryReader.visible(listing.entries, show_hidden: true).map(&:name)
  end

  def test_an_unreadable_directory_reports_permission_denied_instead_of_raising
    skip_if_root
    mkdir "secret"
    touch "secret/plans.txt"
    File.chmod(0o000, path("secret"))

    listing = @reader.list(path("secret"))

    assert_equal [], listing.entries
    assert_equal :denied, listing.error.kind
    assert_match(/permission denied/i, listing.error.message)
  end

  def test_an_unreadable_directory_is_marked_in_its_parents_listing
    skip_if_root
    mkdir "secret"
    File.chmod(0o000, path("secret"))

    secret = entry(@reader.list(@root), "secret")

    assert_equal :directory, secret.kind
    assert_equal "no access", secret.note
  end

  def test_entries_that_cannot_be_inspected_are_still_listed
    skip_if_root
    mkdir "listable"
    touch "listable/inside.txt"
    File.chmod(0o444, path("listable")) # names readable, but no lstat (no x bit)

    listing = @reader.list(path("listable"))

    assert_equal %w[inside.txt], names(listing)
    assert_equal :unknown, listing.entries.first.kind
    assert_match(/permission denied/i, listing.entries.first.note)
  end

  def test_a_broken_symlink_is_a_broken_link_with_its_target
    File.symlink("nowhere.txt", path("dangling"))

    dangling = entry(@reader.list(@root), "dangling")

    assert_equal :broken_link, dangling.kind
    assert_equal "nowhere.txt", dangling.target
  end

  def test_a_symlink_to_a_file_is_a_link
    touch "real.txt"
    File.symlink("real.txt", path("alias"))

    assert_equal :link, entry(@reader.list(@root), "alias").kind
  end

  def test_a_symlinked_directory_is_not_followed_by_default
    mkdir "real"
    File.symlink("real", path("shortcut"))

    shortcut = entry(@reader.list(@root), "shortcut")

    assert_equal :link_directory, shortcut.kind
    assert_equal "real", shortcut.target
    assert_equal %w[real shortcut], names(@reader.list(@root)), "linked directories sort with directories"
  end

  def test_a_symlink_cycle_is_a_broken_link_that_says_so
    File.symlink("ping", path("pong"))
    File.symlink("pong", path("ping"))

    pong = entry(@reader.list(@root), "pong")

    assert_equal :broken_link, pong.kind
    assert_match(/loop/i, pong.note)
  end

  def test_following_links_stops_at_a_link_back_to_an_ancestor
    reader = DirectoryReader.new(follow_links: true)
    mkdir "a/b"
    File.symlink("..", path("a/b/up"))     # back to a: a loop
    File.symlink("/", path("a/b/rootdir")) # elsewhere: followed

    top     = reader.list(@root)
    a       = reader.list(path("a"), ancestors: [top.real])
    b       = reader.list(path("a/b"), ancestors: [top.real, a.real])
    up      = entry(b, "up")
    rootdir = entry(b, "rootdir")

    assert_equal :loop, up.kind
    assert_equal :directory, rootdir.kind
  end

  def test_a_directory_that_vanished_reports_gone
    mkdir "tmp"
    FileUtils.rmdir(path("tmp"))

    listing = @reader.list(path("tmp"))

    assert_equal :gone, listing.error.kind
  end

  def test_a_directory_replaced_by_a_file_reports_gone
    touch "was_a_dir"

    assert_equal :gone, @reader.list(path("was_a_dir")).error.kind
  end

  def test_a_large_directory_is_capped_and_counts_what_it_left_out
    reader = DirectoryReader.new(limit: 3)
    touch(*%w[e d c b a])
    mkdir "z"

    listing = reader.list(@root)

    assert_equal %w[a b c], names(listing), "the first names in order, regardless of kind"
    assert_equal 3, listing.omitted
  end

  def test_a_special_file_is_special
    File.mkfifo(path("pipe"))

    assert_equal :special, entry(@reader.list(@root), "pipe").kind
  end

  def test_a_name_that_is_not_utf8_displays_with_replacement_characters
    raw = "caf\xE9.txt".b

    assert_equal "caf\uFFFD.txt", DirectoryReader.display(raw)
    assert_predicate DirectoryReader.display(raw), :valid_encoding?
  end

  def test_names_that_are_not_utf8_sort_without_raising
    entries = ["b\xFF".b, "A", "a\xFE".dup.force_encoding(Encoding::UTF_8)].map do |name|
      DirectoryReader::Entry.new(name: name, path: name, kind: :file, target: nil, note: nil)
    end

    assert_equal 3, DirectoryReader.sort(entries).length
  end

  def test_a_name_that_is_not_utf8_on_disk_is_listed
    begin
      File.write(path("caf\xE9".b), "")
    rescue Errno::EILSEQ, Encoding::CompatibilityError
      skip "this filesystem refuses names that are not UTF-8 (APFS does)"
    end

    listing = @reader.list(@root)

    assert_equal 1, listing.entries.length
    assert_equal "caf\uFFFD", DirectoryReader.display(listing.entries.first.name)
  end

  def test_listing_never_changes_the_disk
    mkdir "a/b"
    touch "a/f", ".hidden"
    File.symlink("missing", path("broken"))
    before = snapshot

    @reader.list(@root)
    @reader.list(path("a"))
    DirectoryReader.new(follow_links: true).list(@root)

    assert_equal before, snapshot
  end

  private

  def snapshot
    Dir.glob("#{@root}/**/*", File::FNM_DOTMATCH).sort.map { |p| [p, File.lstat(p).then { |s| [s.mode, s.size, s.mtime] }] }
  end
end
