# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# The Counter in docs/mappings.md is run as it is
# printed there: the block after the marker comment is evaluated.
class TestMappingsDoc < Minitest::Test
  DOC = File.read(File.expand_path("../docs/mappings.md", __dir__))
  SNIPPET = DOC[/<!-- readme-test: mappings -->\n```ruby\n(.*?)```/m, 1]

  def setup
    refute_nil SNIPPET, "docs/mappings.md marker or code block moved"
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
