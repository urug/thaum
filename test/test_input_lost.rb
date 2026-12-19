# frozen_string_literal: true

require "test_helper"
require "minitest/mock"
require "timeout"
require "thaum/test"

# When the input reader dies, the run loop quits and Session.run restores
# the terminal, instead of blocking on a queue nothing will ever fill with a
# quit key.
class TestInputLost < Minitest::Test
  class Probe
    include Thaum::App

    def partition
      vertical { region(height: :fill) { @text ||= Thaum::Text.new(content: "hi") } }
    end
  end

  class CountingTerminal < Thaum::Test::FakeTerminal
    attr_reader :teardown_calls

    def initialize = super(cols: 20, rows: 5).tap { @teardown_calls = 0 }
    def teardown = (@teardown_calls += 1)
  end

  class EIOInput
    def readpartial(_n) = raise(Errno::EIO)
    def wait_readable(_timeout) = true
  end

  def teardown
    Thaum::Action.queue = nil
    Thaum::Action.pool  = nil
  end

  def test_loop_quits_on_input_lost
    app = Probe.new
    queue = Thread::Queue.new
    rt = Thaum::Runtime::Loop.new(app:, queue:, terminal: Thaum::Test::FakeTerminal.new(cols: 20, rows: 5),
                                  renderer: Thaum::Test::CapturingRenderer.new, cols: 20, rows: 5)
    rt.start
    queue.push(:input_lost)

    Timeout.timeout(2) { rt.run }
    assert_predicate app, :quit?
  end

  def test_session_quits_and_restores_the_terminal_when_the_reader_fails
    terminal = CountingTerminal.new
    new_reader = Thaum::Input::Reader.method(:new)
    make_reader = ->(queue:, **) { new_reader.call(input: EIOInput.new, queue:) }

    capture_io do
      Thaum::Terminal.stub(:new, terminal) do
        Thaum::Rendering::Renderer.stub(:new, Thaum::Test::CapturingRenderer.new) do
          Thaum::Input::Reader.stub(:new, make_reader) do
            Timeout.timeout(2) { Thaum::Runtime::Session.run(app: Probe.new, tick: 60) }
          end
        end
      end
    end

    assert_equal 1, terminal.teardown_calls
  end
end
