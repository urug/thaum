# frozen_string_literal: true

# Usage: bundle exec ruby examples/keyed_sigils.rb
#
# Demonstrates sigil(key) { ... }: Sigils built inside `partition` that keep
# their state across resizes and repartitions.
#
# ctrl-a shows or hides the "Advanced" field. Type in it, hide it, resize
# the terminal, show it again: the text is still there. Built inline
# (`region { Thaum::TextInput.new }`) it would come back empty.
# Enter on a fruit deletes it: `forget([:row, id])` drops its Button.
# Enter in the name field reports both fields. Esc quits.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

class KeyedSigilsApp
  include Thaum::App

  attr_reader :records

  def initialize
    @records  = [{ id: 1, name: "apples" }, { id: 2, name: "pears" }, { id: 3, name: "plums" }]
    @advanced = false
  end

  def on_mount = focus(sigil(:name))

  def on_key(event)
    if event.key == :escape
      quit
    elsif event.key == "a" && event.ctrl?
      @advanced = !@advanced
      repartition
    end
  end

  def on_event(event)
    case event
    when Thaum::TextInput::SubmittedEvent then report
    when Thaum::Button::PressedEvent      then delete(event.label)
    end
  end

  def partition
    vertical do
      region(height: 1) { sigil(:status) { Thaum::Text.new(content: " ctrl-a advanced  enter on a fruit deletes") } }
      region(height: 1) { sigil(:name) { Thaum::TextInput.new } }
      region(height: 1) { sigil(:advanced) { Thaum::TextInput.new } } if @advanced
      @records.each do |record|
        region(height: 1) { sigil([:row, record[:id]]) { Thaum::Button.new(label: record[:name]) } }
      end
      region(height: :fill) { sigil(:spacer) { Thaum::Spacer.new } }
    end
  end

  private

  # Handlers read state with the no-block lookup instead of keeping ivars.
  def report
    line = " name=#{sigil(:name).value}"
    line += " advanced=#{sigil(:advanced).value}" if @advanced
    sigil(:status).content = line
  end

  def delete(name)
    record = @records.find { |r| r[:name] == name } or return
    @records.delete(record)
    forget([:row, record[:id]])
    repartition
  end
end

KeyedSigilsApp.run if __FILE__ == $PROGRAM_NAME
