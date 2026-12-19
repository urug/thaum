# frozen_string_literal: true

require "test_helper"
require "thaum/test"

# End-to-end coverage that was impossible before the harness: events flow
# through the real Runtime::Loop (process -> Dispatch -> dirty -> Painter) and the
# rendered Buffer reflects the result.
class TestHarnessIntegration < Minitest::Test
  class TickApp
    include Thaum::App

    attr_reader :ticks

    def initialize = @ticks = 0

    def partition
      vertical { region(height: :fill) { @label ||= Thaum::Text.new(content: "0") } }
    end

    def on_tick(_event)
      @ticks += 1
      @label.content = @ticks.to_s
      request_render
    end
  end

  class ClickApp
    include Thaum::App

    attr_reader :pad

    def initialize = @pad = Pad.new

    def partition
      vertical { region(height: :fill) { @pad } }
    end

    class Pad
      include Thaum::Sigil

      attr_reader :clicks

      def initialize = @clicks = []

      def on_mouse(event)
        return unless event.action == :press

        @clicks << [event.x, event.y]
        request_render
      end

      def render(canvas:, theme:)
        canvas.text(x: 0, y: 0, content: "clicks:#{@clicks.length}", fg: theme.fg)
      end
    end
  end

  def test_tick_drives_dispatch_and_repaint
    Thaum::Test::Harness.run(TickApp.new, cols: 8, rows: 3) do |h|
      before = h.frames
      h.tick(delta: 0.1)
      h.tick(delta: 0.1)

      assert_equal 2, h.app.ticks
      assert_includes h.text, "2"
      assert_equal before + 2, h.frames
    end
  end

  def test_tick_event_carries_accumulating_time_and_delta
    seen = []
    app = TickApp.new
    app.define_singleton_method(:on_tick) { |event| seen << [event.time, event.delta] }

    Thaum::Test::Harness.run(app, cols: 8, rows: 3) do |h|
      h.tick(delta: 0.25)
      h.tick(delta: 0.25)
    end

    assert_equal [[0.25, 0.25], [0.5, 0.25]], seen
  end

  def test_resize_repartitions_to_new_size
    Thaum::Test::Harness.run(TickApp.new, cols: 8, rows: 3) do |h|
      h.resize(20, 5)
      h.tick(delta: 0.1) # force a repaint at the new size

      assert_equal 20, h.buffer.width
      assert_equal 5, h.buffer.height
    end
  end

  def test_mouse_press_routes_to_sigil_with_canvas_relative_coords
    app = ClickApp.new

    Thaum::Test::Harness.run(app, cols: 20, rows: 4) do |h|
      h.mouse(action: :press, button: :left, x: 3, y: 1)

      assert_equal [[3, 1]], app.pad.clicks
      assert_includes h.text, "clicks:1"
    end
  end

  # The bug rerenders_on fixes: ProgressBar#value used to be a plain
  # attr_accessor, so a value set off the input path (from an Action, a timer
  # callback — anywhere dispatch isn't auto-dirtying) left the app clean and
  # the bar never repainted. A tick is the right probe: TickEvent deliberately
  # does not auto-dirty, so the only thing that can cause a repaint here is
  # `value=` having set the dirty flag itself.
  def test_value_set_off_the_input_path_repaints_on_the_next_tick
    app = BarApp.new

    Thaum::Test::Harness.run(app, cols: 10, rows: 1) do |h|
      h.tick # flush any residual dirty from start
      before = h.frames

      app.bar.value = 1.0 # off the input path — no event dispatched
      h.tick

      assert_equal before + 1, h.frames
      assert_equal 10, filled_cells(h.buffer)
    end
  end

  def test_equal_value_set_off_the_input_path_does_not_repaint
    app = BarApp.new
    app.bar.value = 0.5

    Thaum::Test::Harness.run(app, cols: 10, rows: 1) do |h|
      h.tick
      before = h.frames

      app.bar.value = 0.5 # same value — the == guard must keep the app clean
      h.tick

      assert_equal before, h.frames
    end
  end

  class BarApp
    include Thaum::App

    attr_reader :bar

    def initialize = @bar = Thaum::ProgressBar.new(value: 0.0)

    def partition
      vertical { region(height: :fill) { @bar } }
    end
  end

  # ProgressBar paints its fill as background color, so count cells whose bg
  # differs from the theme's rather than reading text.
  def filled_cells(buffer)
    accent = Thaum::Themes::DEFAULT.accent
    (0...buffer.width).count { |x| buffer.cell(x: x, y: 0).style.bg == accent }
  end

  # Timers advance from the real tick path, so the harness drives them the
  # same way the run loop does — no wall clock, no sleeping.
  class TimerApp
    include Thaum::App

    attr_reader :beats, :label

    def initialize
      @beats = 0
      @label = Countdown.new
    end

    def partition
      vertical { region(height: :fill) { @label } }
    end

    def on_mount
      every(0.5) { @beats += 1 }
    end

    class Countdown
      include Thaum::Sigil

      attr_reader :fired

      def initialize = @fired = false

      def on_mount
        after(1.0) do
          @fired = true
          request_render
        end
      end

      def render(canvas:, theme:)
        canvas.text(x: 0, y: 0, content: @fired ? "done" : "wait", fg: theme.fg)
      end
    end
  end

  def test_sigil_after_timer_fires_through_tick_dispatch_and_repaints
    app = TimerApp.new

    Thaum::Test::Harness.run(app, cols: 10, rows: 1) do |h|
      h.tick(delta: 0.5)

      refute_predicate app.label, :fired
      assert_includes h.text, "wait"

      before = h.frames
      h.tick(delta: 0.5)

      assert_predicate app.label, :fired
      assert_includes h.text, "done"
      assert_equal before + 1, h.frames, "the timer callback's request_render must repaint"
    end
  end

  def test_app_every_timer_fires_once_per_interval
    app = TimerApp.new

    Thaum::Test::Harness.run(app, cols: 10, rows: 1) do |h|
      4.times { h.tick(delta: 0.25) }

      assert_equal 2, app.beats
    end
  end

  def test_timers_stop_when_the_sigil_is_repartitioned_away
    app = SwappableApp.new

    Thaum::Test::Harness.run(app, cols: 10, rows: 1) do |h|
      h.tick(delta: 0.1)

      assert_equal 1, app.ticker.beats

      app.swap!
      h.tick(delta: 0.1)

      assert_equal 1, app.ticker.beats, "a sigil out of the tree is no longer advanced"
    end
  end

  class SwappableApp
    include Thaum::App

    attr_reader :ticker

    def initialize
      @ticker      = Ticker.new
      @replacement = Thaum::Text.new(content: "gone")
      @swapped     = false
    end

    def swap!
      @swapped = true
      repartition
    end

    def partition
      vertical { region(height: :fill) { @swapped ? @replacement : @ticker } }
    end

    class Ticker
      include Thaum::Sigil

      attr_reader :beats

      def initialize = @beats = 0

      def on_mount
        every(0.1) { @beats += 1 }
      end

      def render(canvas:, theme:)
        canvas.text(x: 0, y: 0, content: @beats.to_s, fg: theme.fg)
      end
    end
  end

  # Click-to-activate through the real path: hit-test → Button#on_mouse →
  # emit → App#on_event, with hover/pressed visible in the rendered buffer.
  class ButtonApp
    include Thaum::App

    attr_reader :presses, :button

    def initialize
      @presses = []
      @button  = Thaum::Button.new(label: "Save")
    end

    def partition
      vertical { region(height: :fill) { @button } }
    end

    def on_event(event)
      @presses << event.label if event.is_a?(Thaum::Button::PressedEvent)
    end
  end

  def test_click_activates_the_button_and_reaches_the_app
    app = ButtonApp.new

    Thaum::Test::Harness.run(app, cols: 10, rows: 1) do |h|
      h.mouse(action: :press, button: :left, x: 4, y: 0)

      assert_predicate app.button, :pressed?

      h.mouse(action: :release, button: :left, x: 4, y: 0)

      assert_equal ["Save"], app.presses
      refute_predicate app.button, :pressed?
    end
  end

  def test_hover_repaints_with_the_hover_background
    app = ButtonApp.new

    Thaum::Test::Harness.run(app, cols: 10, rows: 1) do |h|
      refute_predicate app.button, :hovered?

      before = h.frames
      h.mouse(action: :move, button: nil, x: 4, y: 0)

      assert_predicate app.button, :hovered?
      assert_equal before + 1, h.frames
      assert_equal Thaum::Themes::DEFAULT.hover, h.buffer.cell(x: 4, y: 0).style.bg
    end
  end

  # A stationary held press reports nothing between :press and :release, so
  # a normal slow click spans several silent ticks.
  def test_slow_click_held_through_silent_ticks_still_activates
    app = ButtonApp.new

    Thaum::Test::Harness.run(app, cols: 10, rows: 1) do |h|
      h.mouse(action: :press, button: :left, x: 4, y: 0)
      4.times { h.tick(delta: 0.1) }

      assert_predicate app.button, :pressed?, "a held press must stay pressed"

      h.mouse(action: :release, button: :left, x: 4, y: 0)

      assert_equal ["Save"], app.presses
    end
  end

  # The Button sits on row 0 with nothing below it, so the cursor has
  # somewhere to go that no Sigil claims.
  class ShortButtonApp < ButtonApp
    def partition
      vertical { region(height: 1) { @button } }
    end
  end

  # Pointer capture sends the Button the :drag and :release of its press
  # wherever they happen, but on_mouse_leave still fires when the drag
  # crosses out and clears the press, so a release elsewhere is no click.
  def test_press_then_drag_away_clears_the_stuck_press
    app = ShortButtonApp.new

    Thaum::Test::Harness.run(app, cols: 10, rows: 3) do |h|
      h.mouse(action: :press, button: :left, x: 4, y: 0)

      assert_predicate app.button, :pressed?

      h.mouse(action: :drag, button: :left, x: 4, y: 2)

      refute_predicate app.button, :pressed?
      refute_predicate app.button, :hovered?

      h.mouse(action: :release, button: :left, x: 4, y: 2)

      assert_empty app.presses, "a press released elsewhere must not activate"
    end
  end

  # Dragging back in does not resurrect a press that left: the release then
  # lands on a Button that is no longer pressed.
  def test_press_dragged_out_and_back_in_does_not_activate
    app = ShortButtonApp.new

    Thaum::Test::Harness.run(app, cols: 10, rows: 3) do |h|
      h.mouse(action: :press, button: :left, x: 4, y: 0)
      h.mouse(action: :drag, button: :left, x: 4, y: 2)
      h.mouse(action: :drag, button: :left, x: 4, y: 0)
      h.mouse(action: :release, button: :left, x: 4, y: 0)

      assert_empty app.presses
    end
  end

  def test_moving_off_the_button_clears_hover
    app = ShortButtonApp.new

    Thaum::Test::Harness.run(app, cols: 10, rows: 3) do |h|
      h.mouse(action: :move, x: 4, y: 0)

      assert_predicate app.button, :hovered?

      4.times { h.tick(delta: 0.1) }

      assert_predicate app.button, :hovered?, "a stationary cursor still hovers"

      h.mouse(action: :move, x: 4, y: 2)

      refute_predicate app.button, :hovered?
    end
  end

  # A modal takes every mouse event, so the Button under it has lost the
  # pointer even if the cursor never moved off its rect.
  def test_opening_a_modal_clears_hover_on_the_button_beneath
    app = ShortButtonApp.new

    Thaum::Test::Harness.run(app, cols: 10, rows: 3) do |h|
      h.mouse(action: :move, x: 4, y: 0)

      assert_predicate app.button, :hovered?

      app.show_modal(sigil: Thaum::Text.new(content: "hi"), width: 4, height: 1)
      h.mouse(action: :move, x: 4, y: 0)

      refute_predicate app.button, :hovered?
    end
  end

  # Out-of-rect events are eaten while a modal is up, so the modal Button
  # never sees the :release of a press dragged outside. Dispatch must tell it
  # the pointer left, or the stale press fires on a later release inside.
  def test_modal_button_press_dragged_out_and_released_does_not_fire_later
    app = ShortButtonApp.new
    modal = Thaum::Button.new(label: "Delete")

    Thaum::Test::Harness.run(app, cols: 40, rows: 20) do |h|
      app.show_modal(sigil: modal, width: 10, height: 3, x: 5, y: 5)

      h.mouse(action: :press, button: :left, x: 6, y: 6)
      h.mouse(action: :drag, button: :left, x: 30, y: 15)
      h.mouse(action: :release, button: :left, x: 30, y: 15)

      refute_predicate modal, :pressed?

      h.mouse(action: :press, button: :left, x: 30, y: 15)
      h.mouse(action: :drag, button: :left, x: 6, y: 6)
      h.mouse(action: :release, button: :left, x: 6, y: 6)

      assert_empty app.presses, "a release with no press on the modal Button must not activate"
    end
  end

  # Hiding the modal detaches it, so dispatch forgets it instead of sending
  # on_mouse_leave. A press held through the hide must not survive to fire
  # when the same Button is shown again.
  def test_modal_button_hidden_mid_press_does_not_fire_when_reshown
    app = ShortButtonApp.new
    modal = Thaum::Button.new(label: "Delete")

    Thaum::Test::Harness.run(app, cols: 40, rows: 20) do |h|
      app.show_modal(sigil: modal, width: 10, height: 3, x: 5, y: 5)
      h.mouse(action: :press, button: :left, x: 6, y: 6)
      h.key(:escape)
      h.mouse(action: :release, button: :left, x: 30, y: 15)

      app.show_modal(sigil: modal, width: 10, height: 3, x: 5, y: 5)
      h.mouse(action: :release, button: :left, x: 6, y: 6)

      assert_empty app.presses, "a press held through hide_modal must not activate on re-show"
    end
  end

  # Sigil docs invite overriding on_unmount, and an override need not call
  # super. Clearing a held press must not depend on it.
  class NoSuperButton < Thaum::Button
    def on_unmount; end
  end

  def test_button_overriding_on_unmount_hidden_mid_press_does_not_fire_when_reshown
    app = ShortButtonApp.new
    modal = NoSuperButton.new(label: "Delete")

    Thaum::Test::Harness.run(app, cols: 40, rows: 20) do |h|
      app.show_modal(sigil: modal, width: 10, height: 3, x: 5, y: 5)
      h.mouse(action: :press, button: :left, x: 6, y: 6)
      h.key(:escape)
      h.mouse(action: :release, button: :left, x: 30, y: 15)

      app.show_modal(sigil: modal, width: 10, height: 3, x: 5, y: 5)
      h.mouse(action: :release, button: :left, x: 6, y: 6)

      assert_empty app.presses
    end
  end

  def test_button_replaced_as_modal_mid_press_does_not_fire_when_reshown
    app = ShortButtonApp.new
    modal = NoSuperButton.new(label: "Delete")

    Thaum::Test::Harness.run(app, cols: 40, rows: 20) do |h|
      app.show_modal(sigil: modal, width: 10, height: 3, x: 5, y: 5)
      h.mouse(action: :press, button: :left, x: 6, y: 6)
      app.show_modal(sigil: Thaum::Text.new(content: "other"), width: 10, height: 3, x: 5, y: 5)
      h.mouse(action: :release, button: :left, x: 30, y: 15)

      app.show_modal(sigil: modal, width: 10, height: 3, x: 5, y: 5)
      h.mouse(action: :release, button: :left, x: 6, y: 6)

      assert_empty app.presses
    end
  end

  # Repartition unmounts a leaf the same way hide_modal unmounts a modal.
  class ToggleButtonApp < ButtonApp
    def initialize
      super
      @button      = NoSuperButton.new(label: "Save")
      @placeholder = Thaum::Text.new(content: "-")
      @shown       = true
    end

    def toggle!
      @shown = !@shown
      repartition
    end

    def partition
      vertical do
        region(height: 1) { @shown ? @button : @placeholder }
        region(height: :fill) { Thaum::Text.new(content: "") }
      end
    end
  end

  def test_button_repartitioned_away_mid_press_does_not_fire_when_back
    app = ToggleButtonApp.new

    Thaum::Test::Harness.run(app, cols: 10, rows: 3) do |h|
      h.mouse(action: :press, button: :left, x: 4, y: 0)
      app.toggle!
      h.mouse(action: :release, button: :left, x: 4, y: 2)

      app.toggle!
      h.mouse(action: :release, button: :left, x: 4, y: 0)

      assert_empty app.presses
    end
  end

  def test_moving_off_a_modal_button_clears_hover
    app = ShortButtonApp.new
    modal = Thaum::Button.new(label: "Delete")

    Thaum::Test::Harness.run(app, cols: 40, rows: 20) do |h|
      app.show_modal(sigil: modal, width: 10, height: 3, x: 5, y: 5)

      h.mouse(action: :move, x: 6, y: 6)

      assert_predicate modal, :hovered?

      h.mouse(action: :move, x: 30, y: 15)

      refute_predicate modal, :hovered?
    end
  end

  # The remembered mouse target can be repartitioned out of the tree between
  # two mouse events. A detached Sigil must not hear on_mouse_leave: its
  # thaum_app and handler chain are no longer live.
  class LeaveSwapApp
    include Thaum::App

    attr_reader :watcher

    def initialize
      @watcher     = LeaveWatcher.new
      @replacement = Thaum::Text.new(content: "gone")
      @swapped     = false
    end

    def swap!
      @swapped = true
      repartition
    end

    def partition
      vertical { region(height: 1) { @swapped ? @replacement : @watcher } }
    end

    class LeaveWatcher
      include Thaum::Sigil

      attr_reader :leaves

      def initialize = @leaves = 0
      def on_mouse(_event) = nil
      def on_mouse_leave = @leaves += 1
    end
  end

  def test_mouse_leave_reaches_a_mounted_target
    app = LeaveSwapApp.new

    Thaum::Test::Harness.run(app, cols: 10, rows: 3) do |h|
      h.mouse(action: :move, x: 4, y: 0)
      h.mouse(action: :move, x: 4, y: 2)

      assert_equal 1, app.watcher.leaves
    end
  end

  def test_mouse_leave_skips_a_target_repartitioned_away
    app = LeaveSwapApp.new

    Thaum::Test::Harness.run(app, cols: 10, rows: 3) do |h|
      h.mouse(action: :move, x: 4, y: 0)
      app.swap!
      h.mouse(action: :move, x: 4, y: 2)

      assert_equal 0, app.watcher.leaves, "an unmounted Sigil must not hear on_mouse_leave"
    end
  end

  def test_paste_reaches_the_focused_sigil_and_bubbles_to_the_app
    app = PasteApp.new

    Thaum::Test::Harness.run(app, cols: 20, rows: 3) do |h|
      h.paste("hello")

      assert_equal ["hello"], app.sink.pastes
      assert_equal ["hello"], app.pastes
      assert_includes h.text, "hello"
    end
  end

  class PasteApp
    include Thaum::App

    attr_reader :pastes

    def initialize = @pastes = []

    def sink = @sink ||= Sink.new

    def partition
      vertical { region(height: :fill) { sink } }
    end

    def initial_focus = sink

    def on_paste(event) = @pastes << event.text

    class Sink
      include Thaum::Sigil

      attr_reader :pastes

      def initialize = @pastes = []

      def focusable? = true

      def on_paste(event)
        @pastes << event.text
        request_render
        emit(event) # bubble on to the App, per Sigil#on_paste's default contract
      end

      def render(canvas:, theme:)
        canvas.text(x: 0, y: 0, content: @pastes.join(","), fg: theme.fg)
      end
    end
  end
end
