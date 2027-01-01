# frozen_string_literal: true

require "test_helper"
require "open3"
require "rbconfig"

# Thaum measures widths from its own generated table (see
# test/test_width_table.rb). unicode-display_width is only the oracle that
# table is generated from, so requiring thaum must not load it, or the
# unicode-emoji gem it pulls in. Runs in a subprocess so nothing another test
# file loaded (test_width_table.rb requires both) can mask the result.
class TestRuntimeDependencies < Minitest::Test
  LIB = File.expand_path("../lib", __dir__)

  def test_requiring_thaum_loads_neither_unicode_display_width_nor_unicode_emoji
    script = <<~RUBY
      require "thaum"
      print [defined?(Unicode::DisplayWidth), defined?(Unicode::Emoji),
             $LOADED_FEATURES.grep(%r{/unicode[-_/](display_width|emoji)}).first].inspect
    RUBY
    out, err, status = Open3.capture3(RbConfig.ruby, "-I", LIB, "-e", script)

    assert status.success?, "subprocess failed: #{err}"
    assert_equal "[nil, nil, nil]", out
  end
end
