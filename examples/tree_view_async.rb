# frozen_string_literal: true

# Usage: bundle exec ruby examples/tree_view_async.rb
#
# Demonstrates Thaum::TreeView loading children in the background. The tree
# browses a pretend remote filesystem that takes a moment to answer: opening a
# folder shows "… loading" until a Thaum::Action lists it. The "offline"
# folder always fails, and opening it again retries.
#
# Keys: ↑/↓ move   →/← open/close   enter picks a file   esc quits

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

REMOTE = {
  "projects" => {
    "thaum" => { "lib" => { "thaum.rb" => nil }, "README.md" => nil },
    "notes.txt" => nil
  },
  "photos" => { "2026" => { "beach.jpg" => nil, "snow.jpg" => nil } },
  "offline" => { "unreachable" => nil },
  "todo.txt" => nil
}.freeze

# Background work: lists one remote folder and reports back with an event. It
# never touches the tree; the App hands the result over on the main loop.
class RemoteLister
  include Thaum::Action

  Listed = Thaum::Event.define(:node, :kids)
  Failed = Thaum::Event.define(:node, :error)

  def list(node, latency)
    sleep latency
    path = node.value
    raise IOError, "#{path.join('/')} is unreachable" if path.first == "offline"

    emit Listed.new(node: node, kids: kids_of(path))
  rescue IOError => e
    # Report the failure: without it the folder would stay "loading".
    emit Failed.new(node: node, error: e.message)
  end

  private

  def kids_of(path)
    REMOTE.dig(*path).map do |label, sub|
      Thaum::TreeView::Node.new(label: label, children: sub ? nil : [], value: path + [label])
    end
  end
end

class AsyncTreeHint
  include Thaum::Sigil

  rerenders_on :message

  def initialize
    @message = " →/← open/close   enter picks   esc quits"
  end

  def focusable? = false

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bar_bg)
    canvas.text(content: message, fg: theme.info_fg, bg: theme.bar_bg)
  end
end

class AsyncTreeViewApp
  include Thaum::App

  key_mapping escape: :quit

  # Action results arrive here, on the main loop, where the tree may change.
  event_mapping RemoteLister::Listed           => :listed,
                RemoteLister::Failed           => :failed,
                Thaum::TreeView::SelectedEvent => :picked,
                # Expanding or collapsing: nothing to do; acknowledging it
                # silences the unhandled-event warning.
                Thaum::TreeView::ToggledEvent  => :ignore_event

  attr_reader :tree, :hint

  # latency: seconds each listing takes, standing in for a slow network.
  def initialize(latency: 0.8)
    roots = REMOTE.map do |label, sub|
      Thaum::TreeView::Node.new(label: label, children: sub ? nil : [], value: [label])
    end
    @tree = Thaum::TreeView.new(roots: roots, children_for: lambda { |node|
      RemoteLister.list(node, latency)
      Thaum::TreeView::PENDING
    })
    @hint = AsyncTreeHint.new
  end

  def on_mount
    focus(@tree)
  end

  def partition
    vertical do
      region(height: :fill) { @tree }
      region(height: 1)     { @hint }
    end
  end

  private

  def listed(event) = @tree.loaded(event.node, event.kids)

  def picked(event)
    @hint.message = " picked #{event.node.value.join('/')}"
  end

  def failed(event)
    @tree.load_failed(event.node)
    @hint.message = " #{event.error}"
  end
end

AsyncTreeViewApp.run if __FILE__ == $PROGRAM_NAME
