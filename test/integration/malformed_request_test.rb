require "test_helper"

# Odd input gets a 4xx or a normal page, never a 500.
class MalformedRequestTest < ActionDispatch::IntegrationTest
  include OauthTestHelper

  setup do
    get authenticated_root_path # sets the guest cookie
    @weapon = Weapon.find_by!(name: "Kumokiri")
    @plan = PlanForm.new(subject_type: "Weapon", subject_id: @weapon.id).save(nil, cookies[:guest_token])
  end

  test "a form sent as text or a list is a bad request" do
    [ "x", [ "x" ], [ { "a" => "b" } ] ].each do |odd|
      post plans_path, params: { plan: odd }
      assert_response :bad_request
      patch plan_path(@plan), params: { plan: odd }
      assert_response :bad_request
      patch inventory_item_path("shell_credit"), params: { inventory_item: odd }
      assert_response :bad_request
    end
  end

  test "lists and maps where one value is expected are ignored" do
    [ [ "3" ], { "a" => "b" } ].each do |odd|
      get new_plan_path(step: odd)
      assert_response :success
      get inventory_items_path(plan_id: odd)
      assert_response :success
      get edit_inventory_item_path("shell_credit", plan_id: odd)
      assert_response :success
    end
  end

  test "a value far longer than any field, or with a null byte, is a bad request" do
    [ "9" * 5_000, "a\0b" ].each do |odd|
      patch inventory_quick_entry_path, params: { quantities: { Material.first.id => odd } }
      assert_response :bad_request
      patch inventory_item_path("shell_credit"), params: { inventory_item: { quantity: odd } }
      assert_response :bad_request
      get new_inventory_run_path(place: Source.first.id, runs: odd)
      assert_response :bad_request
      get plan_level_up_path(@plan), params: { level_up: { level: odd } }
      assert_response :bad_request
      post optimizer_select_plan_path, params: { plan_ids: [ odd ] }
      assert_response :bad_request
    end
    patch inventory_quick_entry_path, params: { quantities: { Material.first.id => 10**5_000 } }, as: :json
    assert_response :bad_request
  end

  test "a quantity the database cannot hold is a message, not an error" do
    patch inventory_item_path("shell_credit"), params: { inventory_item: { quantity: "3000000000" } }

    assert_redirected_to inventory_items_path
    assert_match(/2000000000/, flash[:alert])
  end

  test "choosing many plans that are not mine keeps only mine" do
    ids = (1..200).map { |n| (10**19 + n).to_s }
    get optimizer_path, params: { plan_ids: ids + [ @plan.id.to_s ] }

    assert_response :success
    assert_equal [ @plan.id.to_s ], session[:optimizer_plan_ids]
  end

  test "a page in a format it does not have is not acceptable" do
    post "/app/inventory/import.json", params: { data: "x" }
    assert_response :not_acceptable
  end

  test "settings sent without its form, or as text, change nothing" do
    sign_in_with_provider
    [ {}, { user: "x" }, { user: [ "x" ] } ].each do |odd|
      patch update_user_registration_path, params: odd
      assert_response :redirect
    end
  end

  test "an API key name is at most 50 characters" do
    sign_in_with_provider
    assert_no_difference("ApiKey.count") { post api_keys_path, params: { name: "a" * 51 } }
    assert_match(/too long/, flash[:alert])
  end

  test "the page that shows a new API key is not stored by the browser" do
    sign_in_with_provider
    post api_keys_path, params: { name: "bot" }
    follow_redirect!
    assert_match(/no-store/, response.headers["Cache-Control"])
    assert_select ".api-token-reveal[data-turbo-temporary]"
    get edit_user_registration_path
    assert_no_match(/no-store/, response.headers["Cache-Control"].to_s)
  end

  test "the API answers a value that is too long with 400 JSON" do
    user = User.create!(email: "long@example.com", password: "password123")
    token = user.api_keys.create!(name: "k").raw_token
    patch "/api/v1/profile", params: { sol3_phase: "9" * 5_000 }, headers: { "Authorization" => "Bearer #{token}" }

    assert_response :bad_request
    assert_equal "Invalid request parameters", response.parsed_body["error"]
  end

  test "the API answers a body that is not JSON with 400 JSON" do
    user = User.create!(email: "badjson@example.com", password: "password123")
    token = user.api_keys.create!(name: "k").raw_token
    patch "/api/v1/profile", params: "{bad", headers: { "Authorization" => "Bearer #{token}", "CONTENT_TYPE" => "application/json" }

    assert_response :bad_request
    assert_equal "Request body is not valid JSON", response.parsed_body["error"]
  end

  private

  def sign_in_with_provider
    user = User.new(display_name: "odd")
    user.identities.build(provider: "discord", uid: "odd-1")
    user.save!
    mock_oauth(:discord, uid: "odd-1")
    sign_in_via_oauth(:discord)
  end
end
