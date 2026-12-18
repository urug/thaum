# frozen_string_literal: true

# Usage: bundle exec ruby examples/tree_view.rb
#
# Demonstrates Thaum::TreeView over a static project layout. Up/Down move,
# Right/Enter open a folder, Left closes it or jumps to its parent, Enter on a
# file picks it. Click a row to select it, or its ▸/▾ to toggle it.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

PROJECT = {
  "lib" => {
    "thaum" => {
      "sigils" => %w[select.rb table.rb tree_view.rb],
      "app.rb" => nil,
      "sigil.rb" => nil
    },
    "thaum.rb" => nil
  },
  "test" => %w[test_helper.rb test_tree_view.rb],
  "Gemfile" => nil,
  "README.md" => nil
}.freeze

class TreeHint
  include Thaum::Sigil

  rerenders_on :message

  def initialize
    @message = " ↑/↓ move   →/← open/close   enter picks   esc quits"
  end

  def focusable? = false

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bar_bg)
    canvas.text(content: message, fg: theme.info_fg, bg: theme.bar_bg)
  end
end

class TreeViewApp
  include Thaum::App

  attr_reader :picked

  def initialize
    @tree   = Thaum::TreeView.new(roots: Thaum::TreeView.from_hash(PROJECT))
    @hint   = TreeHint.new
    @picked = []
  end

  def on_mount
    focus(@tree)
  end

  def on_key(event)
    quit if event.key == :escape
  end

  def on_event(event)
    return unless event.is_a?(Thaum::TreeView::SelectedEvent)

    path = event.path.map(&:label).join("/")
    @picked << path
    @hint.message = " picked #{path}"
  end

  def partition
    vertical do
      region(height: :fill) { @tree }
      region(height: 1)     { @hint }
    end
  end
end

TreeViewApp.run if __FILE__ == $PROGRAM_NAME
