# frozen_string_literal: true

source "https://rubygems.org"

# Specify your gem's dependencies in thaum.gemspec
gemspec

gem "irb"
gem "rake", "~> 13.0"

gem "minitest", ">= 5.16", "< 7"
# minitest 6 extracted minitest/mock (Object#stub) into its own gem.
gem "minitest-mock"

gem "rubocop", "~> 1.93.0"

# The oracle for lib/thaum/rendering/width_table.rb: `rake unicode:widths`
# regenerates the table from it, and test/test_width_table.rb checks the table
# against it. Pinned so the table and its oracle move together: to pick up a
# new Unicode version, bump this, regenerate, and commit both.
gem "unicode-display_width", "3.3.0"
