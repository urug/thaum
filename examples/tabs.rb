# frozen_string_literal: true

# Usage: bundle exec ruby examples/tabs.rb
#
# Demonstrates Thaum::Tabs. Four tabs along the top; ←/→ navigate, the
# content pane below switches via Tabs::ActivatedEvent. Press esc to quit.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

PAGES = {
  "Overview" => [
    "Thaum is a Ruby TUI framework.",
    "",
    "Sigils render and handle events.",
    "Layouts partition space.",
    "Octagrams package both as composites."
  ],
  "Sigils" => [
    "Built-in sigils:",
    "",
    "  Text, TextInput, Select, Button",
    "  Table, ScrollView",
    "  Spinner, ProgressBar, Checkbox, Tabs"
  ],
  "Themes" => [
    "Eight themes ship with the framework:",
    "",
    "  Catppuccin Mocha / Latte",
    "  Gruvbox Dark, Nord, Dracula",
    "  Solarized Dark / Light, Material"
  ],
  "Keys" => [
    "Universal: Ctrl-C exits.",
    "",
    "Tab / Shift-Tab cycle focus.",
    "Bracketed paste becomes PasteEvent.",
    "Mouse support arrives in a later phase."
  ]
}.freeze

class Page
  include Thaum::Sigil

  def initialize(tabs)
    @tabs = tabs
  end

  def focusable? = false

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bg)
    inner = canvas.border(fg: theme.border, style: :rounded)
    lines = PAGES.fetch(@tabs.current)
    lines.each_with_index do |line, i|
      break if i >= inner.height

      inner.text(content: " #{line}", y: i, fg: theme.fg)
    end
  end
end

class TabsApp
  include Thaum::App

  key_mapping escape: :quit

  # The Page sigil reads @tabs.current at render time: nothing to do;
  # acknowledging the event silences the unhandled-event warning.
  event_mapping Thaum::Tabs::ActivatedEvent => :ignore_event

  def initialize
    @tabs = Thaum::Tabs.new(labels: PAGES.keys)
    @page = Page.new(@tabs)
    @hint = Thaum::Text.new(content: " ←/→ switch tabs   esc quits", bg: :bar_bg, fg: :dim)
  end

  def theme = Thaum::Themes[:catppuccin_mocha]

  def on_mount
    focus(@tabs)
  end

  def partition
    vertical do
      region(height: 1)     { @tabs }
      region(height: :fill) { @page }
      region(height: 1)     { @hint }
    end
  end
end

TabsApp.run
