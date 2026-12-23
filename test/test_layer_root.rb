# frozen_string_literal: true

require "test_helper"

# App and Overlay share what a Layer root does through Concerns::LayerRoot.
# Overlay also includes Octagram, whose initial_focus (by focus_order) and
# thaum_root (TreeIndex's accessor) differ, so LayerRoot has to sit ahead of
# Octagram in Overlay's ancestors.
class TestLayerRoot < Minitest::Test
  def test_layer_root_methods_win_on_app_and_overlay
    [Thaum::App, Thaum::Overlay].each do |layer|
      %i[thaum_root initial_focus thaum_cycle_tab].each do |name|
        assert_equal Thaum::Concerns::LayerRoot, layer.instance_method(name).owner, "#{layer}##{name}"
      end
    end
  end

  def test_octagram_keeps_its_own_initial_focus
    assert_equal Thaum::Octagram, Thaum::Octagram.instance_method(:initial_focus).owner
  end

  def test_the_app_is_not_an_octagram
    refute_includes Thaum::App.ancestors, Thaum::Octagram
  end
end
