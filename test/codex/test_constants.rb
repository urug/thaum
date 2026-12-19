# frozen_string_literal: true

require "test_helper"

# Thaum::Codex is a mixin, so every constant in it is visible unqualified
# inside each class that includes it. private_constant blocks only the
# qualified form (const_get ignores it too, so these tests spell names out).
class TestCodexConstants < Minitest::Test
  # The public request and notification events, plus Navigation. A new
  # constant in Codex is visible in every user's Codex class: keep it out of
  # the mixin, or at least make it private_constant (see codex.rb). This
  # guards Codex's own constants only; public constants of the modules it
  # includes (Octagram and its concerns) leak into a Codex class too.
  PUBLIC = %i[
    Back Navigation TurnFirst TurnLast TurnNext TurnPrev TurnTo TurnedEvent
  ].freeze

  def test_codex_exposes_only_its_public_constants
    assert_equal PUBLIC, Thaum::Codex.constants(false).sort
  end

  def test_internals_are_private
    assert_raises(NameError) { Thaum::Codex::ClassMethods }
    assert_raises(NameError) { Thaum::Codex::HISTORY_LIMIT }
    assert_raises(NameError) { Thaum::Codex::PLAIN_REQUESTS }
    assert_raises(NameError) { Thaum::Codex::TurnFailed }
  end

  def test_consult_and_answer_are_gone
    %i[Answer Consult Trips].each { |name| refute Thaum::Codex.const_defined?(name, false), name }
    %i[consult answer consulting?].each do |verb|
      refute Thaum::Codex.method_defined?(verb), verb
      refute Thaum::Codex::Navigation.method_defined?(verb), verb
    end
  end
end

# The hazard the README documents: inside a class that includes Thaum::Codex,
# a Codex constant wins over the user's top-level constant of the same name,
# because the class's ancestors are searched before Object.
class TestCodexConstantShadowing < Minitest::Test
  # A user's Codex class that means its own top-level Back.
  class Quiz
    include Thaum::Codex

    def unqualified_back = Back
    def qualified_back   = ::Back
  end

  def setup
    refute Object.const_defined?(:Back, false), "a top-level Back already exists"
    @user_back = Object.const_set(:Back, Class.new)
  end

  def teardown
    Object.send(:remove_const, :Back) if @user_back
  end

  def test_unqualified_name_finds_the_codex_constant
    assert_same Thaum::Codex::Back, Quiz.new.unqualified_back
  end

  def test_leading_colons_reach_the_top_level_constant
    assert_same @user_back, Quiz.new.qualified_back
  end
end
