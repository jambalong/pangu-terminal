require "test_helper"

class LogFilterTest < ActionDispatch::IntegrationTest
  test "OAuth codes and pasted inventories are filtered, plain settings are not" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    filtered = filter.filter("code" => "a", "state" => "b", "data" => "c", "plan_data" => "d", "category" => "e")

    assert_equal %w[ [FILTERED] [FILTERED] [FILTERED] d e ], filtered.values
  end
end
