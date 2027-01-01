# frozen_string_literal: true

module Thaum
  # App's constants, kept out of App: users include App, so a constant
  # inside it would hide their own top-level constant of the same name
  # in every App class. See test/test_mixin_constants.rb.
  module AppInternals
    # Class methods added on include.
    module ClassMethods
      # Build and run an instance: `SomeApp.run(log: "/path")`. Forwards the
      # same options as Thaum.run.
      def run(**) = Thaum.run(new, **)
    end
  end
  private_constant :AppInternals

  module App
    include Layout
    include Concerns::LayerRoot
    include Concerns::FocusHandoff
    include Concerns::WaitingChanges
    include Concerns::FocusContainers
    include Concerns::Decree
    include Concerns::OverlayStack
    include Concerns::TabNavigation
    include Concerns::Scheduling
    include Concerns::Delivery

    def self.included(base)
      if defined?(Thaum::Codex) && base.include?(Thaum::Codex)
        raise CodexInAppError, "#{base} includes Thaum::Codex and cannot also be an App; " \
                               "place the Codex as the App's only region instead"
      end

      base.extend(AppInternals::ClassMethods)
      base.extend(Concerns::Mappings) if base.is_a?(Class)
    end

    # Readers spelled out rather than attr_reader'd, so the methods carry
    # the thaum_ prefix while the instance variables keep their names.
    def thaum_in_on_decree = @in_on_decree

    # The Sigil the last mouse event was dispatched to, so
    # Dispatch can call on_mouse_leave when the pointer moves on.
    def thaum_mouse_target = @mouse_target

    def thaum_mouse_target=(target)
      @mouse_target = target
    end

    # Who gets the :drag and :release events of the press in progress: the
    # Sigil it hit, the root (App or overlay) when it hit none, or
    # Runtime::Dispatch::SWALLOW once the capture was cancelled; nil between presses.
    def thaum_mouse_capture = @mouse_capture

    def thaum_mouse_capture=(captor)
      @mouse_capture = captor
    end

    # --- Quit ---

    def quit = (@quit_requested = true)
    def quit? = @quit_requested

    # --- Shutdown ---

    # Framework-internal: set by Runtime::Loop#shutdown just before
    # App#on_unmount, and never cleared: the run is over, so a summon from
    # then on opens nothing (Concerns::OverlayStack#thaum_summon), and
    # neither does after / every (#thaum_left_tree?).
    def thaum_begin_shutdown = (@thaum_shutting_down = true)
    def thaum_shutting_down? = @thaum_shutting_down == true

    # --- Suspend (Ctrl-Z) ---

    # Set by Dispatch on Ctrl-Z; Runtime::Loop consumes it and runs the same
    # suspend choreography as a SIGTSTP.
    def thaum_request_suspend = (@suspend_requested = true)
    def thaum_suspend_requested? = @suspend_requested
    def thaum_clear_suspend_request = (@suspend_requested = false)

    # The thread running this App's loop, its main thread: set by
    # Runtime::Loop#start, nil before then. Concerns::Scheduling refuses
    # timers from any other thread.
    attr_accessor :thaum_main_thread

    # The clock TickEvent#time is read from (Runtime::Loop#start sets it):
    # the monotonic clock under Thaum.run, the Harness's own time, which
    # moves only on a tick, under the Harness.
    attr_writer :thaum_clock

    # The tick time now, for timers to count from; nil before the loop
    # starts.
    def thaum_tick_time = @thaum_clock&.call

    # --- Clipboard ---

    # Set by Runtime::Loop#start.
    attr_writer :thaum_terminal

    # Base64 bytes of an OSC 52 payload past which copy_to_clipboard warns.
    # Many terminals cap the sequence near here and cut it short or drop it.
    CLIPBOARD_WARN_BYTES = 100_000

    # Put text on the system clipboard through the terminal (OSC 52).
    # Returns false, sending nothing, before the app is running, and true
    # once the sequence is written. OSC 52 has no reply, so true doesn't
    # mean the terminal took it. A payload over CLIPBOARD_WARN_BYTES is
    # still sent, with a warning. See docs/clipboard.md for which terminals honor it.
    def copy_to_clipboard(text)
      return false unless @thaum_terminal

      thaum_warn_large_clipboard(text)
      @thaum_terminal.copy_to_clipboard(text)
      true
    end

    # --- Frame requests (the dirty flag) ---

    # Asks for a frame. From a node's render (while Runtime::Painter draws),
    # it warns and does nothing: see #thaum_painting.
    def request_redraw
      return thaum_refuse_from_render("request_redraw asked for no frame") if thaum_painting?

      @dirty = true
    end

    def thaum_dirty? = @dirty
    def thaum_clear_dirty = (@dirty = false)

    # --- Painting ---

    # Framework-internal: Runtime::Painter.paint draws every node inside the
    # block. A frame happens an unpredictable number of times, so while it
    # runs a render's emit, summon (the App's, a Sigil's or an Octagram's),
    # after / every and request_redraw warn and do nothing. The mark is
    # fiber-local, so it holds only for code the paint itself runs: an
    # Action's writes on a pool thread (a redraws_on writer asking for a
    # frame) still take effect mid-paint, and a timer a render schedules on
    # a node with no App yet is refused all the same (Concerns::Scheduling).
    def thaum_painting
      was_painting = Thread.current[:thaum_painting]
      Thread.current[:thaum_painting] = self
      yield
    ensure
      Thread.current[:thaum_painting] = was_painting
    end

    def thaum_painting? = Thread.current[:thaum_painting].equal?(self)

    # Framework-internal: warns that `what` was refused because a render
    # called it, and returns nil. Names only classes and verbs: no user text
    # reaches the log.
    def thaum_refuse_from_render(what)
      Thaum.warn_internal("#{what}: called from render, which runs once per frame", level: :warn)
      nil
    end

    # Framework-internal, for Sigil#emit and Octagram#emit: true, after a
    # warning, when `node`'s emit of `event` goes nowhere: a
    # framework-internal event, or any emit from a render.
    def thaum_drop_emit?(node, event)
      if event.is_a?(Thaum::TickEvent) || event.is_a?(Thaum::ResizeEvent)
        Thaum.warn_internal("dropping #{event.class} from #{node.class}: " \
                            "framework-internal events cannot be emitted from Sigils or Actions",
                            level: :warn)
        return true
      end
      return false unless thaum_painting?

      thaum_refuse_from_render("#{node.class}#emit dropped #{event.class}")
      true
    end

    # --- Mount wiring ---

    def thaum_wire_sigils
      (@leaf_sigils || []).each { |s| s.thaum_app = self }
      thaum_wire_handler_parents(handler_parent: self, app: self, root: self)
    end

    def thaum_app_ref = self

    # The run loop passes the terminal size on resize and resume. It is kept
    # even when partition raises and the previous layout (and @rect) stay,
    # so an overlay is still laid out at the real screen size, and a later
    # plain repartition lays out at that size rather than the stale @rect.
    # Given a size, every open overlay is then laid out at it too; a plain
    # repartition leaves overlays alone.
    def repartition(rect: nil)
      @screen_rect = rect if rect
      super(rect: rect || @screen_rect)
      thaum_repartition_overlays if rect
    end

    # Sets the focused Sigil with no hooks and no mount check, for tests
    # that build a tree by hand. The run loop seeds focus with
    # thaum_seed_focus, which runs the hooks.
    def thaum_set_initial_focus(sigil)
      @focused_sigil = sigil
      thaum_remember_focus(sigil) if sigil
    end

    # --- Dispatch from child (synchronous, main thread) ---

    # A child here is either the focused Sigil (when it emits) or the
    # outermost Octagram (which propagates from its own children). Tab
    # cycling is intercepted before the App's key_mapping and on_key so
    # handlers see :tab with focus already updated.
    def thaum_dispatch_from_child(event)
      thaum_cycle_tab(event, self)
      Runtime::Dispatch.invoke_handler(target: self, event:, label: "App##{handler_name_for(event)}")
    end

    # --- Theme ---

    # The theme the current decree names, under thaum: { theme: } (see
    # Concerns::Decree), or Themes::DEFAULT before the first decree and when
    # the current one names none. The Painter passes it to every render. A
    # reader, not a hook: to choose a theme, decree(thaum: { theme: :nord },
    # ...). An App that defines its own theme raises ThemeOverrideError when
    # it starts.
    def theme = @decree_theme || Themes::DEFAULT

    # Called by Runtime::Loop#start. Checks ownership rather than hooking
    # method_added, so a theme from an included or prepended module is
    # caught too.
    def thaum_check_theme_not_overridden!
      owner = method(:theme).owner
      return if owner.equal?(App)

      raise ThemeOverrideError,
            "#{owner} defines #{self.class}#theme, which no longer sets the theme: App#theme only " \
            "reads the current decree. Remove it and issue decree(thaum: { theme: :name }, ...) from the App, " \
            "for a fixed theme in on_mount (see docs/themes.md)"
    end

    # --- Default App handlers (no-ops — App is top of dispatch chain) ---

    def on_key(event); end
    def on_mouse(event); end
    def on_paste(event); end
    def on_resize(event); end
    def on_tick(event); end
    def on_mount; end
    def on_unmount; end

    # TextInput::ChangedEvent is exempt because of its rate: it fires on every
    # keystroke, and the App can read the value whenever it wants. The
    # ChangedEvents of Checkbox, RadioGroup and MultiSelect fire once per user
    # action and still warn, like every other unhandled event. The warning goes
    # through Thaum.warn_internal: to the log when one is open, else stderr. It
    # names the event's fields by shape (Log.event_shape), not their text, so
    # what the user typed or copied stays out of the log file.
    def on_event(event)
      return if event.is_a?(TextInput::ChangedEvent)

      Thaum.warn_internal("unhandled event: #{Log.event_shape(event)}", level: :warn)
    end

    private

    # Concerns::Scheduling: an App schedules nothing once it is shutting
    # down (its own on_unmount included), since nothing ticks again.
    def thaum_left_tree? = thaum_shutting_down? || super
    def thaum_timer_refusal = "the app is shutting down"
    def thaum_timer_app = self

    def thaum_warn_large_clipboard(text)
      base64 = (text.bytesize + 2) / 3 * 4
      return if base64 <= CLIPBOARD_WARN_BYTES

      Thaum.warn_internal("copy_to_clipboard: #{base64} bytes of base64 is over #{CLIPBOARD_WARN_BYTES}; " \
                          "many terminals cut a payload this size short or drop it", level: :warn)
    end

    def focusable_leaves = (@leaf_sigils || []).select(&:focusable?)

    def handler_name_for(event)
      case event
      when KeyEvent   then "on_key"
      when MouseEvent then "on_mouse"
      when PasteEvent then "on_paste"
      else                 "on_event"
      end
    end
  end
end
