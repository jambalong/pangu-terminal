require "test_helper"

class Api::V1::SubjectsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "subjects@example.com", password: "password123")
    @headers = { "Authorization" => "Bearer #{@user.api_keys.create!(name: "Test Key", can_write: true).raw_token}" }
  end

  test "lists every Resonator then every weapon, each by name" do
    get api_v1_subjects_path, headers: @headers

    assert_response :ok
    expected = Resonator.order(:name).map { |resonator| { "subject_type" => "Resonator", "subject_name" => resonator.name } } +
      Weapon.order(:name).map { |weapon| { "subject_type" => "Weapon", "subject_name" => weapon.name } }
    assert_equal expected, response.parsed_body
  end

  test "an entry can be posted to /plans as it is" do
    get api_v1_subjects_path, headers: @headers

    %w[Resonator Weapon].each do |type|
      entry = response.parsed_body.find { |subject| subject["subject_type"] == type }
      post api_v1_plans_path, params: entry, headers: @headers, as: :json

      assert_response :created, entry.inspect
      get api_v1_subjects_path, headers: @headers
    end
  end

  test "needs a key" do
    get api_v1_subjects_path

    assert_response :unauthorized
  end

  test "stays within a bounded number of queries" do
    count = 0
    counter = ->(*, payload) { count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get api_v1_subjects_path, headers: @headers }

    assert_response :ok
    assert_operator count, :<=, 7 # measured at 5
  end
end
