# frozen_string_literal: true

# Declares OldHome as renamed to a constant moved.rb defines, then requires
# moved.rb. Loaded from moved.rb, so moved.rb is still loading (Moved::Home
# not yet defined) when this runs. See TestRenamedConstant.
require "thaum"

module RenamedFixture
  Thaum.deprecate_renamed_constant(self, :OldHome, to: "RenamedFixture::Moved::Home")
end

require_relative "moved"
