# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require "open3"
require "rbconfig"

# Thaum.deprecate_renamed_constant keeps a renamed constant reachable by its
# old name, warning once through Thaum.warn_deprecated.
class TestRenamedConstant < Minitest::Test
  LIB = File.expand_path("../lib", __dir__)
  FIXTURES = File.expand_path("fixtures/renamed_constant", __dir__)

  module NewHome
    LIMIT = 4096

    module Moved
      ANSWER = 42

      def self.double(n) = n * 2
    end
  end

  module OldHome
    Thaum.deprecate_renamed_constant(self, :LIMIT, to: "TestRenamedConstant::NewHome::LIMIT")
    Thaum.deprecate_renamed_constant(self, :Moved, to: "TestRenamedConstant::NewHome::Moved")
    Thaum.deprecate_renamed_constant(self, :Ping, to: "TestRenamedConstant::OldHome::Pong")
    Thaum.deprecate_renamed_constant(self, :Pong, to: "TestRenamedConstant::OldHome::Ping")
  end

  class ParentHost
    Thaum.deprecate_renamed_constant(self, :LIMIT, to: "TestRenamedConstant::NewHome::LIMIT")
  end

  class ChildHost < ParentHost
    def self.limit_unqualified = LIMIT
  end

  module Autoloaded
    autoload :Broken, File.expand_path("fixtures/renamed_constant/broken_target", __dir__)
  end

  module AutoloadHost
    Thaum.deprecate_renamed_constant(self, :OLD, to: "TestRenamedConstant::Autoloaded::Broken")
  end

  class RecordingSink
    attr_reader :lines

    def initialize = @lines = []
    def open = self
    def write(line) = (@lines << line) && nil
    def close = nil
  end

  def setup
    Thaum::Test.reset_deprecation_warnings
  end

  def teardown
    Thaum::Log.sink = nil
  end

  def test_old_value_name_returns_the_new_value
    capture_io { assert_same NewHome::LIMIT, OldHome::LIMIT }
  end

  def test_old_module_name_is_the_new_module
    capture_io do
      assert_same NewHome::Moved, OldHome::Moved
      assert_equal 42, OldHome::Moved::ANSWER
      assert_equal 6, OldHome::Moved.double(3)
    end
  end

  def test_warns_once_per_old_name
    _, first = capture_io { OldHome::LIMIT }
    _, again = capture_io { OldHome::LIMIT }
    _, other = capture_io { OldHome::Moved }

    assert_match(/TestRenamedConstant::OldHome::LIMIT is deprecated, use TestRenamedConstant::NewHome::LIMIT/,
                 first)
    assert_empty again
    assert_match(/OldHome::Moved is deprecated/, other)
  end

  # Not memoized with const_set: a reset makes the old name warn again.
  def test_warns_again_after_the_deprecation_warnings_reset
    capture_io { OldHome::LIMIT }
    Thaum::Test.reset_deprecation_warnings
    _, err = capture_io { OldHome::LIMIT }

    assert_match(/OldHome::LIMIT is deprecated/, err)
  end

  def test_warning_goes_to_the_log_sink_not_stderr
    Thaum::Log.sink = (sink = RecordingSink.new)
    out, err = capture_io { OldHome::LIMIT }

    assert_empty out
    assert_empty err
    assert_equal 1, sink.lines.size
    assert_match(/OldHome::LIMIT is deprecated/, sink.lines.first)
  end

  def test_other_missing_names_still_raise_name_error
    error = assert_raises(NameError) { OldHome::Nope }
    assert_equal :Nope, error.name
  end

  def test_subclass_reaches_a_rename_registered_on_its_superclass
    _, err = capture_io do
      assert_same NewHome::LIMIT, ChildHost::LIMIT
      assert_same NewHome::LIMIT, ChildHost.limit_unqualified
      assert_same NewHome::LIMIT, ParentHost::LIMIT
    end

    assert_equal 1, err.scan("ParentHost::LIMIT is deprecated").size
  end

  def test_declaring_a_name_a_superclass_still_supplies_raises
    parent = Class.new { const_set(:SUPPLIED, 1) }
    child = Class.new(parent)

    error = assert_raises(ArgumentError) do
      Thaum.deprecate_renamed_constant(child, :SUPPLIED, to: "TestRenamedConstant::NewHome::LIMIT")
    end
    assert_match(/SUPPLIED is still defined/, error.message)
  end

  # A top-level constant of the same name doesn't count: Host::String never
  # reaches ::String, so the rename still has something to do.
  def test_a_top_level_constant_of_the_same_name_does_not_block_the_rename
    host = Class.new
    Thaum.deprecate_renamed_constant(host, :String, to: "TestRenamedConstant::NewHome::LIMIT")

    capture_io { assert_equal 4096, host::String }
  end

  # A NameError from code the lookup runs (here an autoloaded file) is that
  # code's bug, not a missing target: it surfaces unchanged.
  def test_name_error_inside_the_target_file_surfaces_unchanged
    error = assert_raises(NameError) { capture_io { AutoloadHost::OLD } }

    assert_equal :Misspeled, error.name
    refute_match(/renamed/, error.message)
  end

  def test_old_name_is_not_a_defined_constant
    assert_nil defined?(OldHome::LIMIT)
    refute OldHome.const_defined?(:LIMIT)
  end

  # The hook is prepended, so it runs before the host's own const_missing
  # and hands it every name it doesn't own.
  def test_host_with_its_own_const_missing_keeps_it_for_other_names
    host = Module.new
    def host.const_missing(_name) = :own
    Thaum.deprecate_renamed_constant(host, :LIMIT, to: "TestRenamedConstant::NewHome::LIMIT")

    capture_io { assert_equal 4096, host::LIMIT }
    assert_equal :own, host::Other
  end

  def test_declaring_a_name_that_is_still_defined_raises
    host = Module.new
    host.const_set(:STILL_HERE, 1)

    error = assert_raises(ArgumentError) do
      Thaum.deprecate_renamed_constant(host, :STILL_HERE, to: "TestRenamedConstant::NewHome::LIMIT")
    end
    assert_match(/STILL_HERE is still defined/, error.message)
  end

  # Ping and Pong name each other: resolving one must not loop forever.
  def test_old_name_that_resolves_back_to_itself_raises_name_error
    error = assert_raises(NameError) { capture_io { OldHome::Ping } }
    assert_match(/OldHome::Ping .*resolves back to itself/, error.message)
  end

  # PR #74's Thaum::Color forwarder recursed until the stack overflowed when
  # its target's file hadn't finished loading. The old name must raise a
  # NameError then, and work once the file has loaded.
  def test_old_name_used_while_the_new_constants_file_is_still_loading
    script = <<~RUBY
      require "thaum"
      require #{File.join(FIXTURES, 'moved').dump}
      puts "early: \#{RenamedFixture::EARLY.class}: \#{RenamedFixture::EARLY.message}"
      puts "late: \#{RenamedFixture::OldHome::ANSWER}"
    RUBY
    out, err, status = Open3.capture3(RbConfig.ruby, "-I", LIB, "-e", script)

    assert status.success?, "subprocess failed: #{err}"
    assert_match(/^early: NameError: RenamedFixture::OldHome .*RenamedFixture::Moved::Home/, out)
    assert_match(/^late: 42$/, out)
  end
end
