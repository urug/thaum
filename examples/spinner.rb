# frozen_string_literal: true

# Usage: bundle exec ruby examples/spinner.rb
#
# Demonstrates Thaum::Spinner — animation frame driven by a scheduled
# `every` timer.
# Shows the default braille spinner and two custom-frame variants
# stacked side by side. Press esc to quit.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

class SpinnerApp
  include Thaum::App

  def initialize
    @default = Thaum::Spinner.new # ⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏
    @dots    = Thaum::Spinner.new(frames: %w[. .. ...], interval: 0.3)
    @arrow   = Thaum::Spinner.new(frames: %w[← ↖ ↑ ↗ → ↘ ↓ ↙], interval: 0.12)

    @label_a = Thaum::Text.new(content: " default braille", fg: :dim)
    @label_b = Thaum::Text.new(content: " three dots", fg: :dim)
    @label_c = Thaum::Text.new(content: " arrow rotation", fg: :dim)
    @hint    = Thaum::Text.new(content: " esc to quit", fg: :dim)
  end

  def theme = Thaum::Themes::CATPPUCCIN_MOCHA

  def on_key(event)
    quit if event.key == :escape
  end

  def partition
    vertical do
      region(height: 1) { spinner_row(spinner: @default, label: @label_a) }
      region(height: 1) { spinner_row(spinner: @dots,    label: @label_b) }
      region(height: 1) { spinner_row(spinner: @arrow,   label: @label_c) }
      region(height: :fill) { @hint }
    end
  end

  private

  def spinner_row(spinner:, label:)
    horizontal do
      region(width: 4)     { spinner }
      region(width: :fill) { label }
    end
  end
end

SpinnerApp.run
