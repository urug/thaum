# frozen_string_literal: true

# Usage: bundle exec ruby examples/theme_picker.rb
#
# The App's theme is whatever the list cursor is on. The list tells the
# App with an Event each time the cursor lands on another theme, and the
# App issues a decree naming it, so every widget in the preview restyles
# at once. The theme goes under the decree's one reserved key,
# thaum: { theme: }, so the App's own keys, a :theme of its own included,
# would sit beside it.
#
# Type to narrow the list; Escape clears what you typed, then quits.
# Each Panel is a focus group, so Tab moves panel to panel (Themes, the
# tab strip, Account, Activity, Services) and the arrows move inside one:
# ↑/↓ from the name field down to the buttons in Account, the last widget
# focused there coming back when Tab returns. On the tab strip ←/→ switch
# between the Widgets and Colors pages.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

# A Select of theme names that emits HighlightedEvent whenever the cursor
# lands on a different theme, by arrow key or by typing a filter. While
# the filter matches nothing there's no theme under the cursor, so it
# emits nothing and the last theme stays.
class ThemeList < Thaum::Select
  HighlightedEvent = Thaum::Event.define(:name)

  def initialize(names)
    super(items: names.map(&:to_s), filter: true)
  end

  def on_key(event) = announcing { super }
  def on_paste(event) = announcing { super }

  private

  def announcing
    before = current
    yield
    emit(HighlightedEvent.new(name: current.to_sym)) if current && current != before
  end
end

# Every token: a swatch, its name and its value, in as many columns as fit.
class ColorsPage
  include Thaum::Sigil

  COLUMN = 34

  def focusable? = false

  # As many columns as the width fits, and at least as many as the height
  # needs; a column narrower than COLUMN cuts off the value, not the name.
  def render(canvas:, theme:)
    canvas.fill(bg: theme.bg)
    tokens = Thaum::Theme.tokens
    columns = [canvas.width / COLUMN, tokens.size.ceildiv([canvas.height, 1].max), 1].max
    per_column = tokens.size.ceildiv(columns)
    width = [canvas.width / columns, COLUMN].min
    tokens.each_with_index do |token, i|
      row = canvas.row(i % per_column) or next

      x = (i / per_column) * width
      color = theme.public_send(token)
      label = "#{token.to_s.ljust(13)} #{color.is_a?(String) ? color : color.inspect}"
      row.fill(bg: color, x: x + 1, width: 4)
      row.text(content: label[0, width - 7], fg: theme.fg, x: x + 6)
    end
  end
end

# A form: input, checkboxes, a radio group and two buttons.
class Form
  include Thaum::Octagram

  def initialize
    @name    = Thaum::TextInput.new(placeholder: "Your name")
    @notify  = Thaum::Checkbox.new(label: "Email me", checked: true)
    @beta    = Thaum::Checkbox.new(label: "Join the beta")
    @plan    = Thaum::RadioGroup.new(items: %w[Free Pro Team], chosen: 1)
    @save    = Thaum::Button.new(label: "Save")
    @cancel  = Thaum::Button.new(label: "Cancel", disabled: true)
  end

  def partition
    vertical do
      region(height: 1) { @name }
      region(height: 1) { @notify }
      region(height: 1) { @beta }
      region(height: 3) { @plan }
      region(height: 1) do
        horizontal do
          region(width: 10) { @save }
          region(width: 12) { @cancel }
          region(width: :fill) { nil }
        end
      end
    end
  end
end

# Progress, a spinner and a log in each status color.
class Activity
  include Thaum::Octagram

  def initialize
    @progress = Thaum::ProgressBar.new(value: 0.62, label: "Syncing")
    @spinner  = Thaum::Spinner.new
    @log      = Thaum::LogView.new
    @log.append("Build passed", style: :success_fg)
    @log.append("Disk 85% full", style: :warning_fg)
    @log.append("Deploy failed", style: :error_fg)
    @log.append("3 updates available", style: :info_fg)
    @log.append("Last checked 2m ago", style: :muted_fg)
  end

  def partition
    vertical do
      region(height: 1) { @progress }
      region(height: 1) { @spinner }
      region(height: :fill) { @log }
    end
  end
end

# The account form and activity side by side, a table under them.
class WidgetsPage
  include Thaum::Octagram

  def initialize(form, activity, table)
    @form     = form
    @activity = activity
    @table    = table
  end

  def partition
    vertical do
      region(height: 11) do
        horizontal do
          region(width: :fill) { @form }
          region(width: :fill) { @activity }
        end
      end
      region(height: :fill) { @table }
    end
  end
end

class ThemePickerApp
  include Thaum::App

  key_mapping escape: :quit

  # The preview's widgets are only for show.
  SHOWCASE_EVENTS = [
    Thaum::Select::SelectedEvent,
    Thaum::Checkbox::ChangedEvent, Thaum::RadioGroup::ChangedEvent,
    Thaum::Button::PressedEvent, Thaum::Table::SelectedEvent,
    Thaum::TextInput::SubmittedEvent
  ].freeze
  event_mapping(SHOWCASE_EVENTS.to_h { |event| [event, :ignore_event] }
                  .merge(Thaum::Tabs::ActivatedEvent => :show_page,
                         ThemeList::HighlightedEvent => :show_theme))

  STATUS_HINTS = ["tab: next panel", "↑/↓: move", "←/→ on tabs: page", "type: filter", "esc: quit"].freeze

  LIST_WIDTH = Thaum::Themes.names.map(&:length).max + 4

  def initialize
    @list = ThemeList.new(Thaum::Themes.names)
    build_preview
  end

  def on_mount = show_theme(ThemeList::HighlightedEvent.new(name: Thaum::Themes.names.first))

  # The status bar runs the full width, so its hints fit at 80 columns.
  def partition
    vertical do
      region(height: :fill) do
        horizontal do
          region(width: LIST_WIDTH) { @themes_panel }
          region(width: :fill) do
            vertical do
              region(height: 1) { @tabs }
              region(height: :fill) { @tabs.current == "Colors" ? @colors_panel : widgets_page }
            end
          end
        end
      end
      region(height: 1) { @status }
    end
  end

  private

  # The tab strip handles ←/→ itself and tells the App which page is active.
  def show_page = repartition

  # The decree replaces the last whole, so it names the theme every time.
  def show_theme(event) = decree(thaum: { theme: event.name })

  def widgets_page
    @widgets_page ||= WidgetsPage.new(
      Thaum::Panel.new(child: Form.new, title: "Account", padding: 1),
      Thaum::Panel.new(child: Activity.new, title: "Activity", padding: 1),
      Thaum::Panel.new(child: table, title: "Services")
    )
  end

  def build_preview
    @themes_panel = Thaum::Panel.new(child: @list, title: "Themes")
    @tabs         = Thaum::Tabs.new(labels: %w[Widgets Colors])
    @colors_panel = Thaum::Panel.new(child: ColorsPage.new, title: "Tokens", padding: 1)
    @status       = Thaum::StatusBar.new(segments: STATUS_HINTS)
  end

  def table
    Thaum::Table.new(
      headers: %w[Service Region Status],
      rows: [
        %w[api us-east healthy],
        %w[worker eu-west degraded],
        %w[billing us-west healthy],
        %w[search ap-south down]
      ]
    )
  end
end

ThemePickerApp.run if __FILE__ == $PROGRAM_NAME
