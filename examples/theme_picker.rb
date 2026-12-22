# frozen_string_literal: true

# Usage: bundle exec ruby examples/theme_picker.rb
#
# The App's theme is whatever the list cursor is on. Thaum resolves
# app.theme fresh each frame, so a cursor move restyles every widget in
# the preview at once — no events, no context, no on_update.
#
# Type to narrow the list; Escape clears what you typed, then quits.
# Tab moves into the preview, so you can see each widget's focus color.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

# Every token as a swatch and its name, in columns.
class Swatches
  include Thaum::Sigil

  CELL = 20

  def focusable? = false

  def render(canvas:, theme:)
    canvas.fill(bg: theme.bg)
    columns = [canvas.width / CELL, 1].max
    Thaum::Theme.tokens.each_with_index do |token, i|
      row = canvas.row(i / columns) or break

      x = (i % columns) * CELL
      row.fill(bg: theme.public_send(token), x: x, width: 2)
      row.text(content: token.to_s, fg: theme.fg, x: x + 3)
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

class ThemePickerApp
  include Thaum::App

  key_mapping escape: :quit
  # The preview's widgets are only for show.
  SHOWCASE_EVENTS = [
    Thaum::Select::SelectedEvent, Thaum::Tabs::ActivatedEvent,
    Thaum::Checkbox::ChangedEvent, Thaum::RadioGroup::ChangedEvent,
    Thaum::Button::PressedEvent, Thaum::Table::SelectedEvent,
    Thaum::TextInput::SubmittedEvent
  ].freeze
  event_mapping(SHOWCASE_EVENTS.to_h { |event| [event, :ignore_event] })

  LIST_WIDTH = Thaum::Themes.names.map(&:length).max + 4

  def initialize
    @list  = Thaum::Select.new(items: Thaum::Themes.names.map(&:to_s), filter: true)
    @shown = Thaum::Themes.names.first
    build_preview
  end

  # While the filter matches nothing there's no theme under the cursor, so
  # the last one shown stays.
  def theme
    @shown = @list.current&.to_sym || @shown
    Thaum::Themes[@shown]
  end

  def partition
    horizontal do
      region(width: LIST_WIDTH) { @themes_panel }
      region(width: :fill) do
        vertical do
          region(height: 1) { @tabs }
          region(height: 11) do
            horizontal do
              region(width: :fill) { @form_panel }
              region(width: :fill) { @activity_panel }
            end
          end
          region(height: 8)     { @table_panel }
          region(height: :fill) { @palette_panel }
          region(height: 1)     { @status }
        end
      end
    end
  end

  private

  def build_preview
    @themes_panel   = Thaum::Panel.new(child: @list, title: "Themes")
    @tabs           = Thaum::Tabs.new(labels: %w[Overview Activity Settings])
    @form_panel     = Thaum::Panel.new(child: Form.new, title: "Account", padding: 1)
    @activity_panel = Thaum::Panel.new(child: Activity.new, title: "Activity", padding: 1)
    @table_panel    = Thaum::Panel.new(child: table, title: "Services")
    @palette_panel  = Thaum::Panel.new(child: Swatches.new, title: "Tokens")
    @status         = Thaum::StatusBar.new(segments: ["NORMAL", "main", "tab: focus", "esc: quit"])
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
