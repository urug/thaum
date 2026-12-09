# frozen_string_literal: true

require "test_helper"
require "open3"
require "rbconfig"

# Requiring thaum must not monkeypatch core classes. Runs in a subprocess so
# nothing another test file loaded can mask (or fake) the result.
class TestNoCoreExt < Minitest::Test
  LIB = File.expand_path("../lib", __dir__)

  def test_requiring_thaum_does_not_define_string_display_width
    script = 'require "thaum"; print String.method_defined?(:display_width)'
    out, err, status = Open3.capture3(RbConfig.ruby, "-I", LIB, "-e", script)

    assert status.success?, "subprocess failed: #{err}"
    assert_equal "false", out
  end
end
