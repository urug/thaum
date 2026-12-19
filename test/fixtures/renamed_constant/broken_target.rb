# frozen_string_literal: true

# Autoloaded as TestRenamedConstant::Autoloaded::Broken. Its misspelled
# reference must surface as is, not as "Broken is not defined yet".
class TestRenamedConstant
  module Autoloaded
    Broken = Misspeled
  end
end
