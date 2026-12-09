# frozen_string_literal: true

# Driven by test/test_suspend_pty.rb: a minimal app under a real PTY.
require "thaum"

File.write(ARGV.fetch(0), Process.pid.to_s)

class SuspendFixtureApp
  include Thaum::App

  def partition = vertical { region(height: :fill) { @text ||= Thaum::Text.new(content: "ready") } }
  def on_key(event) = (quit if event.key == "q")
end

Thaum.run(SuspendFixtureApp.new)
