# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "thaum/test"
require_relative "../examples/log_reader"

# The example's shortcuts are bare keys. TextInput bubbles Ctrl/Alt chords,
# so the app must not treat Alt-F / Ctrl-/ as "f" / "/".
class TestLogReaderExample < Minitest::Test
  def setup
    @dir  = Dir.mktmpdir("thaum-logreader")
    @path = File.join(@dir, "thaum.log")
    File.write(@path, "")
  end

  def teardown
    FileUtils.remove_entry(@dir) if @dir && File.exist?(@dir)
  end

  def view(h) = h.app.instance_variable_get(:@view)

  def test_modified_shortcut_keys_while_searching_do_not_fire_shortcuts
    Thaum::Test::Harness.run(LogReaderApp.new(@path), cols: 60, rows: 6) do |h|
      h.key("/").type("ab")
      h.key("f", alt: true).key("f", ctrl: true).key("/", alt: true)

      assert_equal :debug, view(h).min_level
      assert_equal "ab", h.focused.value
    end
  end

  def test_bare_f_still_cycles_level_from_the_view
    Thaum::Test::Harness.run(LogReaderApp.new(@path), cols: 60, rows: 6) do |h|
      h.key("f")

      refute_equal :debug, view(h).min_level
    end
  end
end
