# frozen_string_literal: true

require "test_helper"

# The example tests load many examples into one Ruby process, and each
# example defines its classes and constants at the top level. Two examples
# defining the same class would reopen it: the later one's methods replace
# the earlier one's (so an example can draw another's text). Two assigning
# the same constant would replace its value. Ruby warns under -w for both.
class TestExampleConstants < Minitest::Test
  EXAMPLES = Dir[File.expand_path("../examples/*.rb", __dir__)]

  def test_no_two_examples_define_the_same_top_level_class_or_module
    assert_no_shared_names(/\A(?:class|module) ([A-Z]\w*)/)
  end

  def test_no_two_examples_assign_the_same_top_level_constant
    assert_no_shared_names(/\A([A-Z]\w*)\s*\|{0,2}=[^=~]/)
  end

  # Matches each line of every example against `pattern`, whose first
  # capture is a top-level name, and fails if two files share one.
  def assert_no_shared_names(pattern)
    owners = Hash.new { |h, k| h[k] = [] }
    EXAMPLES.each do |file|
      File.foreach(file) do |line|
        name = line[pattern, 1]
        owners[name] << File.basename(file) if name
      end
    end
    shared = owners.transform_values(&:uniq).select { |_, files| files.size > 1 }

    assert_empty shared, "top-level names defined by more than one example: #{shared}"
  end
end
