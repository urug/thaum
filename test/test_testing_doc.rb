# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The two examples in docs/testing.md are whole test files. Each is evaluated
# as it is printed there and its own test methods are run, so an example that
# stops passing fails here.
class TestTestingDoc < Minitest::Test
  DOC = File.read(File.expand_path("../docs/testing.md", __dir__))

  def self.snippet(name) = DOC[/<!-- doc-test: #{name} -->\n```ruby\n(.*?)```/m, 1]

  HARNESS  = snippet("testing-harness")
  SNAPSHOT = snippet("testing-snapshot")

  # Defines the example's classes in a scope of their own and runs every test
  # method of +test_class+. The class is taken back out of Minitest's list, so
  # the suite doesn't run it a second time on its own.
  def run_example(code, test_class)
    scope = Module.new
    scope.module_eval(code)
    klass = scope.const_get(test_class)
    Minitest::Runnable.runnables.delete(klass)
    refute_empty klass.runnable_methods, "#{test_class} has no tests"
    klass.runnable_methods.map { |name| klass.new(name).run }
  end

  def assert_all_passed(results)
    results.each do |result|
      assert result.passed?, "#{result.name}: #{result.failures.map(&:message).join("\n")}"
    end
  end

  def test_harness_example_passes
    refute_nil HARNESS, "docs/testing.md testing-harness marker or code block moved"

    assert_all_passed run_example(HARNESS, :CounterAppTest)
  end

  # The first run writes the snapshot and passes with a warning; the second
  # compares against what it wrote. Run in a scratch directory, so nothing is
  # written into this repo.
  def test_snapshot_example_writes_then_matches_its_snapshot
    refute_nil SNAPSHOT, "docs/testing.md testing-snapshot marker or code block moved"

    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        _, err = capture_io { assert_all_passed run_example(SNAPSHOT, :MySigilTest) }
        assert_match(/snapshot/i, err)

        assert_equal "Hello!", File.read("test/snapshots/my_sigil/greeting.txt").lines.first.strip
        assert_all_passed run_example(SNAPSHOT, :MySigilTest)
      end
    end
  end
end
