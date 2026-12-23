# frozen_string_literal: true

require "test_helper"
require "stringio"

class TestEmitGuards < Minitest::Test
  class EmitFromDecreeSigil
    include Thaum::Sigil

    UserEvent = Thaum::Event.define(:val)

    def on_decree(_decree)
      emit UserEvent.new(val: 1)
    end
  end

  class GuardApp
    include Thaum::App

    def change_decree(hash) = decree(hash)

    attr_reader :sigil

    def initialize
      @sigil = EmitFromDecreeSigil.new
    end

    def partition
      vertical { region(height: :fill) { @sigil } }
    end

    def on_event(_event); end
  end

  def setup
    @app = GuardApp.new
    @app.thaum_run_partition(rect: Thaum::Rect.new(x: 0, y: 0, width: 80, height: 24))
    @app.thaum_wire_sigils
  end

  def test_emit_from_on_decree_raises
    assert_raises(Thaum::EmitFromDecreeError) do
      @app.change_decree({})
    end
  end

  def test_emit_outside_on_decree_does_not_raise
    # baseline: emitting outside on_decree works
    @app.sigil.emit(EmitFromDecreeSigil::UserEvent.new(val: 2))
  end

  def test_emit_tick_event_from_sigil_warns_and_drops
    received = []
    @app.define_singleton_method(:on_event) { |e| received << e }

    captured = capture_stderr do
      @app.sigil.emit(Thaum::TickEvent.new(time: 1.0, delta: 0.1))
    end

    assert_match(/TickEvent/, captured)
    assert_empty received
  end

  def test_emit_resize_event_from_sigil_warns_and_drops
    received = []
    @app.define_singleton_method(:on_event) { |e| received << e }

    captured = capture_stderr do
      @app.sigil.emit(Thaum::ResizeEvent.new(width: 10, height: 10))
    end

    assert_match(/ResizeEvent/, captured)
    assert_empty received
  end

  private

  def capture_stderr
    original = $stderr
    $stderr = StringIO.new
    yield
    $stderr.string
  ensure
    $stderr = original
  end
end
