# frozen_string_literal: true

module Thaum
  # A composite holding named pages in a fixed order, showing one at a time.
  # Place it in a region like any Octagram. See the README's "Codex" section.
  module Codex
    include Octagram

    def self.included(base)
      if base.include?(Thaum::App)
        raise CodexInAppError, "#{base} includes Thaum::App and cannot also be a Codex; " \
                               "place the Codex as the App's only region instead"
      end

      base.extend(ClassMethods)
    end

    # Page declarations, recorded on the class.
    module ClassMethods
      # Declare pages by class, built with no arguments on first visit.
      def pages(**name_to_class)
        name_to_class.each do |name, klass|
          unless klass.is_a?(Class)
            raise PageDeclarationError,
                  "#{codex_label}.pages #{name.inspect}: expected a Class, got #{klass.inspect}"
          end

          declare_page(name, klass)
        end
      end

      # Declare one page whose instance comes from the block, instance_exec'd
      # on the Codex so it can read the Codex's ivars.
      def page(name, &block)
        raise PageDeclarationError, "#{codex_label}.page #{name.inspect} needs a block" unless block

        declare_page(name, block)
      end

      # Opt in to turn_next / turn_prev wrapping at the ends of the order.
      def wraps_around = (@codex_wraps_around = true)

      def wraps_around?
        return @codex_wraps_around if defined?(@codex_wraps_around)

        superclass.respond_to?(:wraps_around?) && superclass.wraps_around?
      end

      def page_names = codex_page_table.keys

      # Framework-internal: name => Class or Proc, inherited pages first.
      def codex_page_table
        inherited = superclass.respond_to?(:codex_page_table) ? superclass.codex_page_table : {}
        inherited.merge(@codex_pages || {})
      end

      # The class name for error messages (anonymous classes have none).
      def codex_label = name || inspect

      private

      def declare_page(name, source)
        unless name.is_a?(Symbol)
          raise PageDeclarationError, "#{codex_label}: page name #{name.inspect} must be a Symbol"
        end
        raise DuplicatePageError, "#{codex_label} already declares page #{name.inspect}" if codex_page_table.key?(name)

        (@codex_pages ||= {})[name] = source
      end
    end
  end
end
