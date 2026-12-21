# frozen_string_literal: true

# Usage: bundle exec ruby examples/scrollbar.rb
#
# Demonstrates scrollbar: on the scrollable Sigils. Each draws a proportional
# Scrollbar inside its own rect: a ScrollView with both bars, a Table and a
# TreeView with a vertical one, and a LogView that follows its tail while a
# timer appends to it.
#
# Mouse: click a track to page toward the click, drag a thumb to scroll (the
#        drag keeps tracking when the pointer leaves the bar).
# Keys:  tab  next pane   arrows/PgUp/PgDn/Home/End  scroll   esc  quit

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

class ScrollbarApp
  include Thaum::App

  key_mapping escape: :quit

  # The panes only demonstrate scrolling: nothing to do; acknowledging these
  # silences the unhandled-event warning.
  event_mapping Thaum::Table::SelectedEvent    => :ignore_event,
                Thaum::TreeView::SelectedEvent => :ignore_event,
                Thaum::TreeView::ToggledEvent  => :ignore_event

  TEXT = (1..200).map { |n| "#{n.to_s.rjust(3)}  #{'the quick brown fox jumps over the lazy dog ' * 2}" }.freeze
  TREE = { "src" => (1..30).map { |n| "file_#{n}.rb" }, "test" => (1..30).map { |n| "test_#{n}.rb" } }.freeze

  attr_reader :text, :table, :tree, :log

  def initialize
    @text  = Thaum::ScrollView.new(rows: TEXT, scrollbar: :both)
    @table = Thaum::Table.new(headers: %w[# square], rows: (1..100).map { |n| [n, n * n] }, scrollbar: true)
    @tree  = Thaum::TreeView.new(roots: Thaum::TreeView.from_hash(TREE), scrollbar: true)
    @log   = Thaum::LogView.new(max_lines: 500, scrollbar: true)
    @lines = 0
    @tree.roots.each { |root| @tree.expand(root) }
  end

  def initial_focus = @text

  def on_mount
    every(0.5) { @log.append("tick #{@lines += 1}") }
  end

  def partition
    vertical do
      region(height: "50%") { panel(@text, "ScrollView, scrollbar: :both") }
      region(height: :fill) do
        horizontal do
          region(width: "33%") { panel(@table, "Table") }
          region(width: "33%") { panel(@tree, "TreeView") }
          region(width: :fill) { panel(@log, "LogView") }
        end
      end
    end
  end

  private

  def panel(child, title)
    @panels ||= {}
    @panels[child] ||= Thaum::Panel.new(child: child, title: title)
  end
end

ScrollbarApp.run if __FILE__ == $PROGRAM_NAME
