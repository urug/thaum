# frozen_string_literal: true

require "concurrent"
require "unicode/display_width"

require_relative "thaum/version"
require_relative "thaum/errors"
require_relative "thaum/renamed_constants"
require_relative "thaum/rendering/style"
require_relative "thaum/rendering/cell"
require_relative "thaum/rect"
require_relative "thaum/rendering/box_drawing"
require_relative "thaum/rendering/glyphs"
require_relative "thaum/rendering/text_layout"
require_relative "thaum/rendering/buffer"
require_relative "thaum/rendering/canvas"
require_relative "thaum/seq"
require_relative "thaum/rendering/color"
require_relative "thaum/terminal"
require_relative "thaum/event"
require_relative "thaum/events"
require_relative "thaum/input/keys"
require_relative "thaum/input/ground_keys"
require_relative "thaum/input/paste_buffer"
require_relative "thaum/chord"
require_relative "thaum/input/parser"
require_relative "thaum/input/reader"
require_relative "thaum/rendering/renderer"
require_relative "thaum/theme"
require_relative "thaum/themes"
require_relative "thaum/log"
require_relative "thaum/log/sink"
require_relative "thaum/log/file_sink"
require_relative "thaum/log/logger"
require_relative "thaum/timer"
require_relative "thaum/scheduler"
require_relative "thaum/concerns/delivery"
require_relative "thaum/concerns/scheduling"
require_relative "thaum/concerns/summoner"
require_relative "thaum/lifecycle"
require_relative "thaum/concerns/mappings"
require_relative "thaum/sigil"
require_relative "thaum/concerns/tree_index"
require_relative "thaum/concerns/repartition_guard"
require_relative "thaum/concerns/keyed_sigils"
require_relative "thaum/concerns/focus_tree"
require_relative "thaum/split"
require_relative "thaum/layout"
require_relative "thaum/octagram"
require_relative "thaum/overlay"
require_relative "thaum/toaster"
require_relative "thaum/overlay_outcomes"
require_relative "thaum/concerns/focus_handoff"
require_relative "thaum/concerns/context_update"
require_relative "thaum/concerns/overlay_stack"
require_relative "thaum/concerns/tab_navigation"
require_relative "thaum/app"
require_relative "thaum/action"
require_relative "thaum/tree"
require_relative "thaum/runtime/hit_test"
require_relative "thaum/runtime/painter"
require_relative "thaum/runtime/dispatch"
require_relative "thaum/runtime/tick_clock"
require_relative "thaum/runtime/loop"
require_relative "thaum/runtime/session"
require_relative "thaum/runtime/suspender"
require_relative "thaum/scrollbar"
require_relative "thaum/sigils/text"
require_relative "thaum/sigils/text_input"
require_relative "thaum/sigils/select"
require_relative "thaum/sigils/button"
require_relative "thaum/sigils/scroll_view"
require_relative "thaum/sigils/table"
require_relative "thaum/sigils/spinner"
require_relative "thaum/sigils/progress_bar"
require_relative "thaum/sigils/checkbox"
require_relative "thaum/sigils/radio_group"
require_relative "thaum/sigils/multi_select"
require_relative "thaum/sigils/status_bar"
require_relative "thaum/sigils/tabs"
require_relative "thaum/sigils/spacer"
require_relative "thaum/sigils/rule"
require_relative "thaum/sigils/text_area"
require_relative "thaum/sigils/tree_view"
require_relative "thaum/sigils/log_view"
require_relative "thaum/octagrams/panel"
require_relative "thaum/octagrams/panel/join_check"
require_relative "thaum/codex/events"
require_relative "thaum/codex"
require_relative "thaum/codex/navigation"

module Thaum
  # The logger `Thaum.log` returns — memoized, reads the active sink per call
  # so it tracks the per-run sink set by the run loop. No-op when no sink.
  def self.log
    @log ||= Log::Logger.new
  end

  # Route a framework-internal warning. When a sink is open it goes to the log
  # file at the given level (so the companion reader colorizes it like any
  # other line); otherwise it falls back to stderr. Never raises — a failing
  # sink write must not defeat safe_invoke's keep-the-terminal-sane contract.
  def self.warn_internal(message, level:)
    if Log.sink
      begin
        log.public_send(level, message)
        return
      rescue StandardError
        # Sink write failed — fall through to stderr.
      end
    end
    warn "[Thaum] #{message}"
  end

  # Whether a node mounted mid-session whose key_mapping / event_mapping names a
  # missing method raises (true, as under Thaum::Test::Harness) or is logged
  # (false, in a running app). Startup always raises.
  def self.strict_mappings? = @strict_mappings || false

  # Framework-internal: the test Harness turns this on for its lifetime and restores it on close.
  def self.thaum_strict_mappings=(value)
    @strict_mappings = value
  end

  # Messages warn_deprecated has already sent. Thaum::Test clears it.
  DEPRECATIONS_WARNED = Concurrent::Set.new
  private_constant :DEPRECATIONS_WARNED

  # Warn through warn_internal that a spelling is deprecated, once per
  # process per message, so a deprecated call in a render loop doesn't
  # flood the log.
  def self.warn_deprecated(message)
    return unless DEPRECATIONS_WARNED.add?(message)

    warn_internal("#{message} (removed in 1.0)", level: :warn)
  end

  # Invoke a handler, rescuing any exception so a bug in user code can't
  # leave the terminal in raw mode + alt screen. Routes class, message, and
  # backtrace through warn_internal (log file when active, else stderr).
  def self.safe_invoke(label)
    yield
  rescue MissingMappedMethodError
    raise
  rescue StandardError => e
    warn_internal("unhandled exception in #{label}: #{Log.format_exception(e)}", level: :error)
    nil
  end

  # Terminal columns +str+ occupies once Canvas has drawn it: one glyph per
  # grapheme cluster, each 0-2 columns, control characters replaced by
  # 1-column placeholders. Widgets measure through here so their layout
  # agrees with what lands on screen. Internal: not part of the public API.
  def self.display_width(str) = Rendering::Glyphs.string_width(str)

  # Startup entry point. Blocks until app.quit is called. Returns nil.
  def self.run(app, tick: 0.1, threads: 4, log: nil)
    Runtime::Session.run(app:, tick:, threads:, log:)
  end

  # Quick-start: build an anonymous Thaum::App from the block body and run it,
  # in place of defining a named class. The block is an ordinary class body —
  # define `partition` and handlers with `def`:
  #
  #   Thaum.app do
  #     def partition
  #       vertical { region(height: :fill) { Thaum::Text.new(content: "Hello") } }
  #     end
  #
  #     def on_key(event)
  #       quit if event.key == :escape
  #     end
  #   end
  #
  # Forwards the same options as Thaum.run.
  def self.app(**, &block)
    raise ArgumentError, "Thaum.app requires a block" unless block

    klass = Class.new { include App }
    klass.class_eval(&block)
    klass.run(**)
  end
end
