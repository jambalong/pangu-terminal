require "test_helper"

class Api::V1::ProfileControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "profile@example.com", password: "password123")
    @api_key = @user.api_keys.create!(name: "Test Key", can_write: true)
    @raw_token = @api_key.raw_token
  end

  test "returns 200 and updates sol3_phase with valid value" do
    patch api_v1_profile_path, params: { sol3_phase: 5 }, headers: auth_headers, as: :json

    assert_response :ok
    assert_equal 5, JSON.parse(response.body)["sol3_phase"]
  end

  test "returns 422 when sol3_phase is below range" do
    patch api_v1_profile_path, params: { sol3_phase: 0 }, headers: auth_headers, as: :json

    assert_response :unprocessable_entity
    assert_equal "sol3_phase must be an integer between 1 and 8", JSON.parse(response.body)["error"]
  end

  test "returns 422 when sol3_phase is above range" do
    patch api_v1_profile_path, params: { sol3_phase: 9 }, headers: auth_headers, as: :json

    assert_response :unprocessable_entity
    assert_equal "sol3_phase must be an integer between 1 and 8", JSON.parse(response.body)["error"]
  end

  test "returns 422 when sol3_phase is not a number" do
    [ "1e999", "true", "[]", "{}" ].each do |value|
      patch api_v1_profile_path, params: %({"sol3_phase": #{value}}), headers: auth_headers.merge("CONTENT_TYPE" => "application/json")

      assert_response :unprocessable_entity, value
    end
  end

  test "returns 422 when sol3_phase is missing" do
    patch api_v1_profile_path, params: {}, headers: auth_headers, as: :json

    assert_response :unprocessable_entity
    assert_equal "sol3_phase must be an integer between 1 and 8", JSON.parse(response.body)["error"]
  end

  test "returns 401 when unauthenticated" do
    patch api_v1_profile_path, params: { sol3_phase: 5 }, as: :json

    assert_response :unauthorized
  end

  test "GET answers with the SOL3 phase and nothing else" do
    @user.update!(sol3_phase: 5)

    get api_v1_profile_path, headers: auth_headers

    assert_response :ok
    assert_equal({ "sol3_phase" => 5 }, response.parsed_body)
  end

  test "GET answers null when the SOL3 phase is not set" do
    get api_v1_profile_path, headers: auth_headers

    assert_response :ok
    assert_equal({ "sol3_phase" => nil }, response.parsed_body)
  end

  test "GET returns 401 when unauthenticated" do
    get api_v1_profile_path

    assert_response :unauthorized
  end

  test "GET shows what PATCH set" do
    patch api_v1_profile_path, params: { sol3_phase: 6 }, headers: auth_headers, as: :json
    get api_v1_profile_path, headers: auth_headers

    assert_equal({ "sol3_phase" => 6 }, response.parsed_body)
  end

  test "GET stays within a bounded number of queries" do
    count = 0
    counter = ->(*, payload) { count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get api_v1_profile_path, headers: auth_headers }

    assert_response :ok
    assert_operator count, :<=, 5 # measured at 3
  end

  private

    def auth_headers
      { "Authorization" => "Bearer #{@raw_token}" }
    end
end
