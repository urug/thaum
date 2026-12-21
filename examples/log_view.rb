# frozen_string_literal: true

# Usage: bundle exec ruby examples/log_view.rb
#
# Demonstrates Thaum::LogView, an append-only line buffer that follows the
# tail. A timer appends a line every 0.3s; "a" runs a background Action whose
# result is appended when it comes back.
#
# Keys: ↑/↓ PgUp/PgDn Home or wheel  scroll (pauses following)
#       End  resume following   a  run an Action   c  clear   esc  quit

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

# Background work: reports back with an event, never touches the view.
class LogViewFetch
  include Thaum::Action

  FetchedEvent = Thaum::Event.define(:summary)

  def fetch(id)
    emit FetchedEvent.new(summary: "fetch ##{id} done: 42 rows")
  end
end

class LogViewApp
  include Thaum::App

  key_mapping "a"    => :fetch,
              "c"    => :clear_log,
              escape: :quit

  # An Action's result arrives here, on the main loop, where append is safe.
  event_mapping LogViewFetch::FetchedEvent => :fetched

  LEVELS = [
    ["INFO ", :info_fg,    "request served in 12ms"],
    ["DEBUG", :muted_fg,   "cache hit for key user:7"],
    ["INFO ", :info_fg,    "request served in 31ms"],
    ["WARN ", :warning_fg, "slow query (412ms)"],
    ["ERROR", :error_fg,   "upstream timed out"]
  ].freeze

  attr_reader :log

  def initialize
    @log     = Thaum::LogView.new(max_lines: 1_000)
    @bar     = Thaum::StatusBar.new(segments: status_segments)
    @count   = 0
    @fetches = 0
  end

  def initial_focus = @log

  def on_mount
    every(0.3) { emit_line }
  end

  def on_tick(_event)
    @bar.segments = status_segments
  end

  def partition
    vertical do
      region(height: :fill) { @log }
      region(height: 1)     { @bar }
    end
  end

  private

  def fetch = LogViewFetch.fetch(@fetches += 1)
  def clear_log = @log.clear
  def fetched(event) = @log.append("FETCH #{event.summary}", style: :success_fg)

  def emit_line
    tag, token, message = LEVELS[@count % LEVELS.size]
    @count += 1
    @log.append(format("%<n>05d %<tag>s %<message>s", n: @count, tag: tag, message: message), style: token)
  end

  def status_segments
    [
      "#{@log.size} lines",
      @log.follow? ? "following" : "paused",
      "[end] follow  [a] action  [c] clear  [esc] quit"
    ]
  end
end

LogViewApp.run if __FILE__ == $PROGRAM_NAME
