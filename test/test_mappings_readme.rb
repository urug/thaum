# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# The Counter in the README's "Key and event mappings" section is run as it is
# printed there: the block after the marker comment is evaluated.
class TestMappingsReadme < Minitest::Test
  README = File.read(File.expand_path("../README.md", __dir__))
  SNIPPET = README[/<!-- readme-test: mappings -->\n```ruby\n(.*?)```/m, 1]

  def setup
    refute_nil SNIPPET, "README marker or code block moved"
    @scope = Module.new
    @scope.module_eval(SNIPPET)
  end

  def count(h) = h.app.instance_variable_get(:@counter).instance_variable_get(:@count)

  def test_up_and_down_change_the_count
    Thaum::Test::Harness.run(@scope::CounterApp.new, cols: 40, rows: 8) do |h|
      h.key(:up).key(:up).key(:down)

      assert_equal 1, count(h)
    end
  end

  def test_escape_bubbles_to_the_app_and_quits
    Thaum::Test::Harness.run(@scope::CounterApp.new, cols: 40, rows: 8) do |h|
      h.key(:escape)

      refute_predicate h, :running?
    end
  end
end
