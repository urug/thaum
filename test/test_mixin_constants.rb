# frozen_string_literal: true

require "test_helper"

# Users `include` these mixins, so every constant in the mixin or in a module
# it includes is found unqualified inside the user's class, before the user's
# own top-level constant of the same name. private_constant doesn't stop that
# (it only blocks `Thaum::X::Y`), so an internal constant has to live outside
# the ancestor chain, in a module nobody includes.
class TestMixinConstants < Minitest::Test
  MIXINS = %i[App Layout Octagram Overlay Sigil Codex].freeze

  # Constants a mixin's ancestor may hold on purpose, by ancestor. Anything
  # else found through an including class's ancestors is a leak.
  ALLOWED = {
    # Public and documented as Thaum::App::CLIPBOARD_WARN_BYTES. Any constant
    # that name reaches is in an App class's ancestors, so it stays visible
    # there by choice; the "Name clashes" note in docs/codex.md says so.
    "Thaum::App" => %i[CLIPBOARD_WARN_BYTES],
    # Public events, documented with the shadowing hazard in docs/codex.md's
    # "Name clashes".
    "Thaum::Codex" => %i[
      Back Navigation TurnFirst TurnLast TurnNext TurnPrev TurnTo TurnedEvent
    ]
  }.freeze

  # Module#constants skips private constants, which shadow all the same, so
  # also try every capitalized word in lib/ with const_defined?, which sees them.
  CANDIDATES = Dir[File.expand_path("../lib/**/*.rb", __dir__)]
               .flat_map { |path| File.read(path).scan(/\b[A-Z]\w*\b/) }
               .uniq.map(&:to_sym).freeze

  MIXINS.each do |mixin|
    define_method(:"test_#{mixin.downcase}_leaks_no_constants_into_an_including_class") do
      leaks = leaked_constants(Thaum.const_get(mixin))

      assert_empty leaks, "a class including Thaum::#{mixin} sees these Thaum constants " \
                          "unqualified: #{leaks.join(', ')}"
    end
  end

  private

  def leaked_constants(mixin)
    including = Class.new { include mixin }
    including.ancestors.filter_map { |a| a.name&.start_with?("Thaum::") && a }.flat_map do |ancestor|
      found = (ancestor.constants(false) | CANDIDATES.select { |c| ancestor.const_defined?(c, false) })
      (found - ALLOWED.fetch(ancestor.name, [])).sort.map { |c| "#{ancestor.name}::#{c}" }
    end
  end
end

# The hazard itself: a user's top-level constant must win inside a class that
# includes a Thaum mixin. A class keyword, not Class.new, so lookup starts in
# the class rather than at the top level.
class TestMixinConstantShadowing < Minitest::Test
  class UserApp
    include Thaum::App

    def passes = MAX_DEFERRED_PASSES
  end

  class UserCodex
    include Thaum::Codex

    def limit = HISTORY_LIMIT
  end

  def setup
    @defined = []
    %i[MAX_DEFERRED_PASSES HISTORY_LIMIT].each do |name|
      refute Object.const_defined?(name, false), "a top-level #{name} already exists"
      Object.const_set(name, :users_own)
      @defined << name
    end
  end

  def teardown
    @defined.each { |name| Object.send(:remove_const, name) }
  end

  def test_an_app_class_sees_the_users_top_level_constant
    assert_equal :users_own, UserApp.new.passes
  end

  def test_a_codex_class_sees_the_users_top_level_constant
    assert_equal :users_own, UserCodex.new.limit
  end
end
