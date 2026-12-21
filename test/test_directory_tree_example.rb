# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "minitest/mock"
require "thaum/test"
require_relative "../examples/directory_tree"

# Drives the shipped example, and its real DirectoryLister Action, over a temp
# directory through the harness so it can't rot. The listing rules themselves
# are tested in test/directory_tree/test_directory_reader.rb.
class TestDirectoryTreeExample < Minitest::Test
  # Holds posted Action work until run_all, so a test can look at the tree
  # while a load is still in flight. The Harness's own pool runs it inline.
  class DeferredPool
    def initialize = @jobs = []
    def post(&job) = @jobs << job
    def size = @jobs.size

    def run_all
      @jobs.shift.call until @jobs.empty?
    end

    def run_first = @jobs.shift.call
  end

  def setup
    @root = Dir.mktmpdir("thaum-dirtree")
    FileUtils.mkdir_p(path("src/lib"))
    FileUtils.mkdir_p(path("docs"))
    File.write(path("src/main.rb"), "")
    File.write(path("README.md"), "")
    File.write(path(".env"), "")
  end

  def teardown
    Dir.glob("#{@root}/**/*", File::FNM_DOTMATCH).each do |p|
      File.chmod(0o755, p) if File.directory?(p) && !File.symlink?(p)
    end
    FileUtils.remove_entry(@root)
  end

  def path(name) = File.join(@root, name)

  def run_app(deferred: false, rows: 14, **)
    app = DirectoryTreeApp.new(@root, unicode: false, **)
    Thaum::Test::Harness.run(app, cols: 120, rows: rows) do |h|
      pool = DeferredPool.new
      Thaum::Action.pool = pool if deferred
      # The root's listing, posted from on_mount, waits in the queue until
      # the harness steps once.
      h.tick
      yield h, pool
    end
  end

  # Moves the cursor to the row whose label contains text.
  def select_row(h, text)
    tree = h.app.tree
    node = tree.visible_nodes.find { |n| n.label.include?(text) } or flunk "no row with #{text.inspect}:\n#{h.text}"
    tree.current = node
    h.tick
  end

  def test_the_root_opens_on_start_with_directories_first
    run_app do |h|
      lines = h.text.lines.map(&:rstrip)

      assert_includes lines[0], "d #{@root}/"
      assert_operator(lines.index { |l| l.include?("d docs/") }, :<, lines.index { |l| l.include?("- README.md") })
      assert_operator(lines.index { |l| l.include?("d src/") }, :<, lines.index { |l| l.include?("- README.md") })
    end
  end

  def test_hidden_files_are_hidden_until_dot_shows_them
    run_app do |h|
      refute_includes h.text, ".env"

      h.type(".")
      assert_includes h.text, "- .env"

      h.type(".")
      refute_includes h.text, ".env"
    end
  end

  def test_hiding_files_moves_the_cursor_off_a_hidden_entry
    run_app do |h|
      h.type(".")
      select_row(h, ".env")
      h.type(".")

      assert_equal File.basename(@root), File.basename(h.app.tree.current.value.path)
    end
  end

  def test_a_directory_shows_loading_until_its_listing_arrives
    run_app(deferred: true) do |h, pool|
      pool.run_all # the root
      h.tick
      select_row(h, "src/")
      h.key(:right)

      assert_includes h.text, "… loading"

      pool.run_all
      h.tick

      refute_includes h.text, "loading"
      assert_includes h.text, "- main.rb"
    end
  end

  def test_the_status_line_shows_the_selected_path
    run_app do |h|
      select_row(h, "README.md")

      assert_includes h.text, path("README.md")
    end
  end

  # The scrollbar scrolls the view without moving the cursor, so the status
  # line keeps naming the row the cursor is on, even once it is out of view.
  def test_the_scrollbar_pages_while_the_status_line_keeps_the_cursors_path
    30.times { |i| File.write(path(format("file%02d.txt", i)), "") }

    run_app(rows: 10) do |h|
      tree = h.app.tree
      bar  = h.buffer.width - 1
      assert_equal "█", h.buffer.cell(x: bar, y: 0).char

      select_row(h, "docs/")
      h.mouse(action: :press, button: :left, x: bar, y: 7)
      h.tick

      assert_operator tree.offset, :>, 0
      refute_includes h.text, "docs/"
      assert_equal "docs", tree.current.label.split.last.chomp("/")
      assert_includes h.text.lines[8], path("docs")
    end
  end

  def test_an_unreadable_directory_says_permission_denied_in_the_tree
    skip "permissions don't apply to root" if Process.uid.zero?
    FileUtils.mkdir_p(path("secret"))
    File.chmod(0o000, path("secret"))

    run_app do |h|
      assert_includes h.text, "x secret/  (no access)"

      select_row(h, "secret/")
      h.key(:right)

      assert_includes h.text, "! permission denied"
    end
  end

  def test_a_broken_symlink_shows_its_target_and_why
    File.symlink("nowhere", path("dangling"))

    run_app do |h|
      assert_includes h.text, "! dangling -> nowhere  (no such file or directory)"
    end
  end

  def test_a_symlinked_directory_is_shown_but_not_opened
    File.symlink("src", path("shortcut"))

    run_app do |h|
      assert_includes h.text, "l shortcut/ -> src"
      select_row(h, "shortcut/")
      h.key(:right)

      refute_includes h.text, "main.rb"
    end
  end

  def test_following_links_marks_a_loop_instead_of_opening_it
    File.symlink(".", path("src/again"))

    run_app(follow_links: true) do |h|
      select_row(h, "src/")
      h.key(:right)

      assert_includes h.text, "@ again/ -> .  (loops back)"
      select_row(h, "again/")
      h.key(:right)

      refute_includes h.text, "loading"
    end
  end

  def test_a_directory_that_vanished_before_opening_is_marked_gone
    run_app do |h|
      FileUtils.rm_rf(path("docs"))
      select_row(h, "docs/")
      h.key(:right)

      assert_includes h.text, "d docs/  (gone)"
      refute_includes h.text, "loading"
    end
  end

  def test_the_status_line_keeps_a_message_about_the_row_just_reached
    run_app do |h|
      FileUtils.rm_rf(path("docs"))
      h.key(:down).key(:right) # docs, with no tick between moving and the message
      h.tick

      assert_includes h.text, "#{path('docs')}   gone since it was listed"
    end
  end

  def test_a_note_row_shows_its_directory_in_the_status_line
    5.times { |i| File.write(path("docs/page#{i}.md"), "") }

    run_app(limit: 2) do |h|
      select_row(h, "docs/")
      h.key(:right)
      select_row(h, "more not shown")

      assert_match(/^ #{Regexp.escape(path('docs'))} *$/, h.text)
    end
  end

  def test_a_large_directory_shows_how_many_entries_it_left_out
    5.times { |i| File.write(path("docs/page#{i}.md"), "") }

    run_app(limit: 2) do |h|
      select_row(h, "docs/")
      h.key(:right)

      assert_includes h.text, "... 3 more not shown"
    end
  end

  def test_a_listing_that_never_answers_times_out
    run_app(deferred: true, load_timeout: 5) do |h, pool|
      pool.run_all
      h.tick
      select_row(h, "src/")
      h.key(:right)
      assert_includes h.text, "… loading"

      h.tick(delta: 6)

      refute_includes h.text, "loading"
      assert_includes h.text, "timed out"
    end
  end

  def test_an_answer_that_comes_after_the_timeout_is_ignored
    run_app(deferred: true, load_timeout: 5) do |h, pool|
      pool.run_all
      h.tick
      select_row(h, "src/")
      h.key(:right)
      h.tick(delta: 6)
      h.key(:right) # open it again: a second listing starts
      assert_equal 2, pool.size

      pool.run_first # the first listing answers late
      h.tick

      assert_includes h.text, "… loading", "the late answer was taken for the second listing's"
      pool.run_all
      h.tick
      assert_includes h.text, "- main.rb"
    end
  end

  def test_a_listing_that_raises_ends_loading_and_says_why
    run_app do |h|
      select_row(h, "src/")
      Dir.stub(:children, ->(*) { raise "disk on fire" }) { h.key(:right) }

      refute_includes h.text, "loading"
      assert_includes h.text, "RuntimeError: disk on fire"
    end
  end

  def test_r_reads_the_selected_directory_again
    run_app do |h|
      select_row(h, "src/")
      h.key(:right)
      File.write(path("src/new.rb"), "")
      refute_includes h.text, "new.rb"

      h.type("r")

      assert_includes h.text, "- new.rb"
    end
  end

  # A directory whose reload found it gone keeps its place under its parent,
  # so r on its row reads the parent again and clears the mark once it's back.
  def test_r_on_a_directory_found_gone_reads_its_parent_again
    run_app do |h|
      select_row(h, "docs/")
      h.key(:right)
      FileUtils.rm_rf(path("docs"))
      h.type("r")
      assert_includes h.text, "d docs/  (gone)"

      FileUtils.mkdir_p(path("docs"))
      h.type("r")

      refute_includes h.text, "(gone)"
    end
  end

  # Hidden while its listing was in flight, a dot-directory takes the listing
  # anyway, and shows it once dotfiles are shown again.
  def test_a_dot_directory_hidden_while_loading_shows_its_children_later
    FileUtils.mkdir_p(path(".cache"))
    File.write(path(".cache/blob"), "")

    run_app(deferred: true) do |h, pool|
      pool.run_all
      h.type(".")
      select_row(h, ".cache/")
      h.key(:right)
      h.type(".")
      pool.run_all
      h.tick
      h.type(".")

      assert_includes h.text, "- blob"
    end
  end

  # With --follow-links, a link pointed somewhere else is a different
  # directory: reading its parent again drops what was open under it.
  def test_a_retargeted_link_does_not_keep_the_old_targets_children
    File.write(path("docs/guide.md"), "")
    File.symlink("docs", path("link"))

    run_app(follow_links: true) do |h|
      select_row(h, "link/")
      h.key(:right)
      assert_includes h.text, "guide.md"

      File.unlink(path("link"))
      File.symlink("src", path("link"))
      select_row(h, "README.md")
      h.type("r")

      refute_includes h.text, "guide.md"
    end
  end

  # Reading a directory again, or toggling dotfiles, doesn't leave Nodes
  # behind in the app's bookkeeping: not the entries it read again, nor the
  # "more not shown" and "hidden" rows it replaced.
  def test_reloads_and_toggles_keep_no_stale_nodes
    5.times { |i| File.write(path("docs/page#{i}.md"), "") }
    2.times { |i| File.write(path("src/lib/.hidden#{i}"), "") }

    run_app(limit: 4) do |h|
      [%w[docs/], %w[src/], %w[lib/]].each do |(dir)|
        select_row(h, dir)
        h.key(:right)
      end
      parents = h.app.instance_variable_get(:@parent)
      before = parents.size

      3.times do
        h.type(".")
        h.type(".")
        ["more not shown", "main.rb", "hidden"].each do |row|
          select_row(h, row)
          h.type("r")
        end
      end

      assert_equal before, parents.size
    end
  end

  def test_unicode_mode_draws_icons
    run_app(rows: 14) do |h|
      refute_includes h.text, "📁"
    end
    app = DirectoryTreeApp.new(@root, unicode: true)
    Thaum::Test::Harness.run(app, cols: 120, rows: 14) do |h|
      h.tick
      assert_includes h.text, "📁 docs/"
      assert_includes h.text, "📄 README.md"
    end
  end

  def test_icons_are_letters_unless_the_locale_says_utf8
    assert DirectoryTreeApp.unicode_terminal?({ "LANG" => "en_US.UTF-8" })
    assert DirectoryTreeApp.unicode_terminal?({ "LC_ALL" => "C.utf8", "LANG" => "C" })
    refute DirectoryTreeApp.unicode_terminal?({ "LANG" => "C" })
    refute DirectoryTreeApp.unicode_terminal?({ "LC_ALL" => "C", "LANG" => "en_US.UTF-8" })
    refute DirectoryTreeApp.unicode_terminal?({ "LANG" => "en_US.UTF-8", "TERM" => "linux" })
    refute DirectoryTreeApp.unicode_terminal?({})
  end

  def test_escape_quits
    run_app do |h|
      h.key(:escape)

      refute h.running?
    end
  end

  def test_browsing_never_changes_the_disk
    File.symlink("nowhere", path("dangling"))
    before = snapshot

    run_app do |h|
      h.type(".")
      h.key(:down).key(:right).key(:down).key(:right).type("r").key(:enter)
    end

    assert_equal before, snapshot
  end

  private

  def snapshot
    Dir.glob("#{@root}/**/*", File::FNM_DOTMATCH).sort.map { |p| [p, File.lstat(p).then { |s| [s.mode, s.size, s.mtime] }] }
  end
end
