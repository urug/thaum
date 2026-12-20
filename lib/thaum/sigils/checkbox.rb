# frozen_string_literal: true

module Thaum
  # Tri-state boolean: unchecked, checked, indeterminate. Space (or Enter)
  # toggles between unchecked and checked; indeterminate is set
  # programmatically and any user toggle clears it. Emits Checkbox::ChangedEvent
  # with the new :checked value.
  #
  # style: :switch draws an on/off switch in place of the box, with the
  # knob on the left when unchecked and on the right when checked; keys
  # and events are the same.
  #
  #   Thaum::Checkbox.new(label: "Wi-Fi", style: :switch)   # (●  ) Wi-Fi
  class Checkbox
    include Sigil

    ChangedEvent = Thaum::Event.define(:checked)

    # The mark drawn before the label, by style and state. Each style's
    # marks are one width, so the label doesn't move when the state does.
    MARKS = {
      box:    { unchecked: "[ ]", checked: "[X]", indeterminate: "[-]" },
      switch: { unchecked: "(●  )", checked: "(  ●)", indeterminate: "( - )" }
    }.freeze
    private_constant :MARKS

    attr_reader :checked, :indeterminate, :style
    attr_accessor :label

    def initialize(checked: false, indeterminate: false, label: nil, style: :box)
      @checked       = checked
      @indeterminate = indeterminate
      @label         = label
      @style         = check_style!(style)
    end

    def checked?       = @checked
    def indeterminate? = @indeterminate

    # One row as wide as its mark and label. See region(width: :content).
    def content_size(**) = { width: Thaum.display_width(line), height: 1 }

    def indeterminate=(value)
      @indeterminate = value
      @checked = false if value
    end

    def on_key(event)
      return emit(event) if event.ctrl? || event.alt? # Ctrl/Alt-Space are not activation

      case event.key
      when " ", :enter then toggle
      else emit(event)
      end
    end

    def render(canvas:, theme:)
      canvas.fill(bg: theme.bg)
      fg = focused? ? theme.accent : theme.fg
      canvas.text(content: line, fg: fg, bg: theme.bg, highlight: focused?)
    end

    private

    def check_style!(style)
      return style if MARKS.key?(style)

      raise ArgumentError, "Checkbox style: must be #{MARKS.keys.map(&:inspect).join(' or ')}, got #{style.inspect}"
    end

    def toggle
      @indeterminate = false
      @checked = !checked?
      emit ChangedEvent.new(checked: checked?)
    end

    def line = "#{mark} #{@label}".rstrip

    def mark
      state = if indeterminate? then :indeterminate
              elsif checked? then :checked
              else :unchecked
              end
      MARKS.fetch(@style).fetch(state)
    end
  end
end
