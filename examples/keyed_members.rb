# frozen_string_literal: true

# Usage: bundle exec ruby examples/keyed_members.rb
#
# Demonstrates member(key) { ... }: Sigils built inside `partition` that keep
# their state across resizes and repartitions.
#
# ctrl-a shows or hides the "Advanced" field. Type in it, hide it, resize
# the terminal, show it again: the text is still there. Built inline
# (`region { Thaum::TextInput.new }`) it would come back empty.
# Enter on a fruit deletes it: `forget([:row, id])` drops its Button.
# Enter in the name field reports both fields. Esc quits.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "thaum"

class KeyedMembersApp
  include Thaum::App

  key_mapping escape:   :quit,
              "ctrl+a" => :toggle_advanced

  event_mapping Thaum::TextInput::SubmittedEvent => :report,
                Thaum::Button::PressedEvent      => :delete

  attr_reader :records

  def initialize
    @records  = [{ id: 1, name: "apples" }, { id: 2, name: "pears" }, { id: 3, name: "plums" }]
    @advanced = false
  end

  def on_mount = focus(member(:name))

  def partition
    vertical do
      region(height: 1) { member(:status) { Thaum::Text.new(content: " ctrl-a advanced  enter on a fruit deletes") } }
      region(height: 1) { member(:name) { Thaum::TextInput.new } }
      region(height: 1) { member(:advanced) { Thaum::TextInput.new } } if @advanced
      @records.each do |record|
        region(height: 1) { member([:row, record[:id]]) { Thaum::Button.new(label: record[:name]) } }
      end
      region(height: :fill) { member(:spacer) { Thaum::Spacer.new } }
    end
  end

  private

  def toggle_advanced
    @advanced = !@advanced
    repartition
  end

  # Mapped methods read state with the no-block lookup instead of keeping ivars.
  def report
    line = " name=#{member(:name).value}"
    line += " advanced=#{member(:advanced).value}" if @advanced
    member(:status).content = line
  end

  def delete(event)
    record = @records.find { |r| r[:name] == event.label } or return
    @records.delete(record)
    forget([:row, record[:id]])
    repartition
  end
end

KeyedMembersApp.run if __FILE__ == $PROGRAM_NAME
