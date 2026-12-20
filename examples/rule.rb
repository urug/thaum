# frozen_string_literal: true

# Usage: bundle exec ruby examples/rule.rb
#
# Demonstrates Thaum::Rule: horizontal dividers in each Canvas line style,
# titles at the left, center and right, and a vertical Rule between two
# columns. Press esc to quit.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

class RuleApp
  include Thaum::App

  STYLES = %i[light rounded double heavy dashed dotted ascii].freeze

  def initialize
    @titled = [
      Thaum::Rule.new(title: "left", align: :left),
      Thaum::Rule.new(title: "center"),
      Thaum::Rule.new(title: "right", align: :right, fg: :accent)
    ]
    @styles  = STYLES.map { |style| Thaum::Rule.new(title: style.to_s, style: style) }
    @divider = Thaum::Rule.new(vertical: true)
    @hint    = Thaum::Text.new(content: " esc quits", fg: :dim)
  end

  def theme = Thaum::Themes::CATPPUCCIN_MOCHA

  def on_key(event)
    quit if event.key == :escape
  end

  def partition
    vertical do
      region(height: :fill) do
        horizontal do
          region(width: :fill) { column(@titled) }
          region(width: 3) { @divider }
          region(width: :fill) { column(@styles) }
        end
      end
      region(height: 1) { @hint }
    end
  end

  private

  def column(rules)
    vertical do
      rules.each { |rule| region(height: 2) { rule } }
      region(height: :fill) { Thaum::Spacer.new }
    end
  end
end

RuleApp.run if __FILE__ == $PROGRAM_NAME
