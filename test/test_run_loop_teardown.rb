# frozen_string_literal: true

require "test_helper"
require "minitest/mock"

# Drives RunLoop.run headlessly (fake terminal, runtime, and input reader) to
# check what it leaves behind for a host process that keeps running.
class TestRunLoopTeardown < Minitest::Test
  SIGNALS = %w[WINCH TSTP CONT].freeze

  class FakeTerminal
    attr_reader :teardown_calls

    def initialize = (@teardown_calls = 0)
    def setup = nil
    def size = [80, 24]
    def teardown = (@teardown_calls += 1)
  end

  class FakeRuntime
    def start = nil
    def run = nil
  end

  class FakeReader
    def initialize(stop_error: nil) = (@stop_error = stop_error)
    def start = nil
    def stop = (raise @stop_error if @stop_error)
  end

  def setup
    @host_handlers = SIGNALS.to_h { |sig| [sig, proc {}] }
    @saved = SIGNALS.to_h { |sig| [sig, Signal.trap(sig, @host_handlers[sig])] }
    @terminal = FakeTerminal.new
  end

  def teardown
    @saved.each { |sig, handler| Signal.trap(sig, handler) }
    Thaum::Action.queue = nil
    Thaum::Action.pool  = nil
  end

  def test_run_restores_the_host_signal_handlers
    run_loop(reader: FakeReader.new)

    SIGNALS.each do |sig|
      assert_same @host_handlers[sig], current_handler(sig), "#{sig} handler not restored"
    end
  end

  def test_terminal_and_traps_are_restored_even_if_a_teardown_step_raises
    capture_io do
      run_loop(reader: FakeReader.new(stop_error: RuntimeError.new("reader boom")))
    end

    assert_equal 1, @terminal.teardown_calls
    SIGNALS.each do |sig|
      assert_same @host_handlers[sig], current_handler(sig), "#{sig} handler not restored"
    end
  end

  private

  def run_loop(reader:)
    Thaum::Terminal.stub(:new, @terminal) do
      Thaum::Runtime.stub(:new, FakeRuntime.new) do
        Thaum::Input::Reader.stub(:new, reader) do
          Thaum::RunLoop.run(app: Object.new, tick: 60)
        end
      end
    end
  end

  # Read the installed handler without changing it.
  def current_handler(sig)
    handler = Signal.trap(sig, "DEFAULT")
    Signal.trap(sig, handler)
    handler
  end
end
