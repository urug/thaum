# frozen_string_literal: true

require "test_helper"
require "thaum/test"
require "open3"
require "rbconfig"

# Thaum::Color moved to Thaum::Rendering::Color in 0.5. The old name keeps
# working until 1.0, warning once.
class TestColorDeprecatedAlias < Minitest::Test
  NEW = Thaum::Rendering::Color
  LIB = File.expand_path("../lib", __dir__)

  def setup
    Thaum::Test.reset_deprecation_warnings
  end

  def test_constants_forward_to_the_new_module
    capture_io do
      assert_same NEW::ANSI_16, Thaum::Color::ANSI_16
      assert_same NEW::HEX_COLOR_PATTERN, Thaum::Color::HEX_COLOR_PATTERN
    end
  end

  def test_methods_forward_to_the_new_module
    capture_io do
      assert_equal NEW.detect("COLORTERM" => "truecolor"), Thaum::Color.detect("COLORTERM" => "truecolor")
      assert_equal NEW.to_escape("#ff0000", capability: :truecolor, base: 38),
                   Thaum::Color.to_escape("#ff0000", capability: :truecolor, base: 38)
      assert_respond_to Thaum::Color, :to_escape
    end
  end

  def test_warns_once
    _, first = capture_io { Thaum::Color::ANSI_16 }
    _, again = capture_io { Thaum::Color.detect({}) }
    assert_match(/Thaum::Color is deprecated, use Thaum::Rendering::Color/, first)
    assert_empty again
  end

  # Private parts of the module stay private under the old name.
  def test_private_constants_and_methods_stay_private
    assert_raises(NameError) { Thaum::Color::CUBE_LEVELS }
    assert_raises(NoMethodError) { Thaum::Color.hex_to_256(r: 0, g: 0, b: 0) }
    refute_respond_to Thaum::Color, :hex_to_256 # rubocop:disable Naming/VariableNumber
  end

  # In 0.4 lib/thaum/color.rb had no dependencies, so requiring it alone
  # gave a working Thaum::Color. Runs in a subprocess so thaum isn't preloaded.
  def test_requiring_the_old_file_alone_still_works
    script = 'require "thaum/color"; print Thaum::Color.detect({}), " ", Thaum::Color::ANSI_16.size'
    out, err, status = Open3.capture3(RbConfig.ruby, "-I", LIB, "-e", script)

    assert status.success?, "subprocess failed: #{err.lines.last}"
    assert_equal "none 16", out
    assert_match(/Thaum::Color is deprecated, use Thaum::Rendering::Color/, err)
  end
end
