require "test_helper"

class PlansHelperTest < ActionView::TestCase
  test "forte_configs returns array of forte configuration hashes" do
    configs = forte_configs
    assert configs.is_a?(Array)
    assert configs.any? { |c| c[:key] == "basic_attack" }
    assert configs.any? { |c| c[:key] == "forte_circuit" }
  end
end
