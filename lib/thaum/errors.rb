# frozen_string_literal: true

module Thaum
  class Error < StandardError; end
  class LayoutError < Error; end
  class EmitFromUpdateError < Error; end
  class FocusOrderError < Error; end
  # A Codex was asked to turn to a page it does not declare.
  class MissingPageError < Error; end
  # A Codex declared the same page name twice.
  class DuplicatePageError < Error; end
  # A Codex page declaration was malformed (not a Class, not a Symbol, no block).
  class PageDeclarationError < Error; end
  # Thaum::Codex and Thaum::App were included into the same class.
  class CodexInAppError < Error; end
  # A key_mapping spec can never match a key event the terminal delivers.
  class KeyMappingError < Error; end
  # A key_mapping / event_mapping Symbol names a method the node lacks.
  # Thaum.safe_invoke lets it through: it is only raised where it must stop
  # the app (startup, or under the test Harness).
  class MissingMappedMethodError < KeyMappingError; end
end
