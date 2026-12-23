# frozen_string_literal: true

module Thaum
  class Error < StandardError; end
  class LayoutError < Error; end
  class EmitFromDecreeError < Error; end
  class FocusOrderError < Error; end
  # A Codex was asked to turn to a page it does not declare.
  class MissingPageError < Error; end
  # A Codex declared the same page name twice.
  class DuplicatePageError < Error; end
  # A Codex page declaration was malformed (not a Class, not a Symbol, no block).
  class PageDeclarationError < Error; end
  # Thaum::Codex and Thaum::App were included into the same class.
  class CodexInAppError < Error; end
  # An App (or a module it includes or prepends) defines #theme, which is a
  # reader of the decree's thaum: { theme: } since ADRs 0008 and 0009, not a
  # hook.
  class ThemeOverrideError < Error; end
  # A key_mapping / event_mapping declaration is invalid.
  class KeyMappingError < Error; end
  # A key_mapping / event_mapping names a method the node lacks, or can't
  # call with no arguments or with the event.
  # Thaum.safe_invoke lets it through: it is only raised where it must stop
  # the app (startup, or under the test Harness).
  class MissingMappedMethodError < KeyMappingError; end
end
