# frozen_string_literal: true

require "test_helper"

class TestCodexDeclaration < Minitest::Test
  class PageA
    include Thaum::Sigil
  end

  class PageB
    include Thaum::Sigil
  end

  class Shop
    include Thaum::Codex

    pages order: PageA, customers: PageB
    page(:invoice) { PageA.new }
    page(:help)    { PageB.new }
  end

  def test_page_names_are_in_declaration_order_across_both_forms
    assert_equal %i[order customers invoice help], Shop.page_names
  end

  def test_pages_rejects_an_instance
    error = assert_raises(Thaum::PageDeclarationError) do
      Class.new { include Thaum::Codex }.pages(a: PageA.new)
    end
    assert_includes error.message, ":a"
  end

  def test_pages_rejects_a_non_symbol_name
    assert_raises(Thaum::PageDeclarationError) do
      Class.new { include Thaum::Codex }.pages("a" => PageA)
    end
  end

  def test_page_rejects_a_non_symbol_name
    assert_raises(Thaum::PageDeclarationError) do
      Class.new { include Thaum::Codex }.page("a") { PageA.new }
    end
  end

  def test_page_requires_a_block
    assert_raises(Thaum::PageDeclarationError) do
      Class.new { include Thaum::Codex }.page(:a)
    end
  end

  def test_duplicate_name_across_forms_raises
    klass = Class.new do
      include Thaum::Codex

      def self.name = "DupCodex"

      pages x: PageA
    end
    error = assert_raises(Thaum::DuplicatePageError) { klass.page(:x) { PageB.new } }
    assert_includes error.message, "DupCodex"
    assert_includes error.message, ":x"
  end

  class Base
    include Thaum::Codex

    pages a: PageA, b: PageB
  end

  class Derived < Base
    pages c: PageA
  end

  def test_subclass_appends_pages_and_leaves_parent_alone
    assert_equal %i[a b c], Derived.page_names
    assert_equal %i[a b], Base.page_names
  end

  def test_subclass_duplicate_of_inherited_page_raises
    assert_raises(Thaum::DuplicatePageError) { Class.new(Base) { pages a: PageB } }
  end

  def test_wraps_around_is_off_by_default_and_inherited
    refute_predicate Base, :wraps_around?
    wrapping = Class.new(Base) { wraps_around }

    assert_predicate wrapping, :wraps_around?
    assert_predicate Class.new(wrapping), :wraps_around?
  end

  def test_codex_includes_octagram
    assert_includes Shop.ancestors, Thaum::Octagram
  end

  def test_codex_then_app_raises
    assert_raises(Thaum::CodexInAppError) do
      Class.new do
        include Thaum::Codex
        include Thaum::App
      end
    end
  end

  def test_app_then_codex_raises
    assert_raises(Thaum::CodexInAppError) do
      Class.new do
        include Thaum::App
        include Thaum::Codex
      end
    end
  end
end
