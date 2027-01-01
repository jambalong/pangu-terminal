require "test_helper"

class Api::V1::PlanUpdateTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "plan-write@example.com", password: "password123")
    @headers = { "Authorization" => "Bearer #{@user.api_keys.create!(name: "Writer", can_write: true).raw_token}" }
    @read_only = { "Authorization" => "Bearer #{@user.api_keys.create!(name: "Reader").raw_token}" }
    @weapon_plan = plan_for(@user, Weapon.find_by!(name: "Kumokiri"), target_level: 40, target_ascension_rank: 2)
    @plan = plan_for(@user, Resonator.find_by!(name: "Chisa"), target_level: 80, target_ascension_rank: 5, basic_attack_target: 6, intro_skill_node_2: 0)
  end

  test "changes the fields sent, keeps the rest and recalculates" do
    other_attributes = -> { @plan.reload.attributes.except("plan_data", "updated_at") }
    @plan.update!(position: 5)
    @plan.share!
    before = other_attributes.call
    inventory = @user.inventory_items.order(:id).pluck(:material_id, :quantity)

    patch_plan @plan, { target_level: "90", target_ascension_rank: 6 }

    assert_response :ok
    configuration = response.parsed_body["configuration"]
    assert_equal [ 90, 6, 1, 6 ], [ configuration["target_level"], configuration["target_ascension_rank"], configuration["current_level"], configuration.dig("target_skill_levels", "basic_attack") ]
    assert_equal false, configuration.dig("forte_node_upgrades", "intro_skill", "stat_bonus_tier_2")
    assert_equal true, configuration.dig("forte_node_upgrades", "intro_skill", "stat_bonus_tier_1")
    expected = plan_for(User.create!(email: "plan-write-fresh@example.com", password: "password123"), @plan.subject,
                        target_level: 90, target_ascension_rank: 6, basic_attack_target: 6, intro_skill_node_2: 0)
    assert_equal expected.plan_data["output"], @plan.reload.plan_data["output"]
    assert_equal before, other_attributes.call
    assert_equal inventory, @user.inventory_items.order(:id).pluck(:material_id, :quantity)

    get api_v1_plan_path(@plan), headers: @headers
    assert_equal configuration, response.parsed_body["configuration"]
  end

  test "Forte nodes turn on and off with true, false, 1, 0 and their text" do
    { false => false, true => true, "false" => false, "true" => true, 0 => false, 1 => true, "0" => false, "1" => true }.each do |value, expected|
      patch_plan @plan, { basic_attack_node_1: value }

      assert_response :ok, value.inspect
      assert_equal expected, response.parsed_body.dig("configuration", "forte_node_upgrades", "basic_attack", "stat_bonus_tier_1"), value.inspect
    end
  end

  test "blank fields and an empty body keep the plan as it is" do
    stored = @plan.plan_data

    [ { target_level: nil, basic_attack_target: "", subject_type: "", subject_name: nil }.to_json, "{}", "" ].each do |body|
      patch api_v1_plan_path(@plan), params: body, headers: json_headers

      assert_response :ok, body.inspect
      assert_equal stored, @plan.reload.plan_data, body.inspect
    end
  end

  test "a body with no field the API knows is a 422 and leaves the plan" do
    json = { target_level: 90 }.to_json
    [
      [ json, nil ],
      [ json, "text/plain" ],
      [ { target_lvl: 90 }.to_json, "application/json" ],
      [ { plan: { target_level: 90 } }.to_json, "application/json" ],
      [ "{}", "text/plain" ]
    ].each do |body, type|
      assert_unchanged(@plan) { patch api_v1_plan_path(@plan), params: body, headers: @headers.merge("Content-Type" => type) }

      message = "Send at least one field to change, as a JSON object with Content-Type: application/json."
      assert_equal [ 422, { "errors" => [ message ] } ], answer, [ body, type ].inspect
    end
  end

  test "an unknown field next to a known one is ignored, and the subject alone changes nothing" do
    patch_plan @plan, { target_lvl: 1, basic_attack_target: 7 }

    assert_response :ok
    assert_equal 7, @plan.reload.plan_data.dig("input", "target_skill_levels", "basic_attack")

    assert_unchanged(@plan) { patch_plan @plan, { subject_name: "Chisa" } }
    assert_response :ok
  end

  test "form-encoded changes work" do
    patch api_v1_plan_path(@weapon_plan), params: { target_level: "50", target_ascension_rank: "3" }, headers: @headers

    assert_response :ok
    assert_equal 50, @weapon_plan.reload.plan_data.dig("input", "target_level")
  end

  test "the same subject may be sent back" do
    patch_plan @plan, { subject_type: "Resonator", subject_name: "Chisa", target_level: 85, target_ascension_rank: 6 }

    assert_response :ok
  end

  test "another subject is a 422 and leaves the plan" do
    [ { subject_name: "Aalto" }, { subject_type: "Weapon" }, { subject_type: "Weapon", subject_name: "Kumokiri" }, { subject_name: [ "Chisa" ] }, { subject_type: 5 } ].each do |change|
      assert_unchanged(@plan) { patch_plan @plan, change.merge(target_level: 90, target_ascension_rank: 6) }

      assert_equal [ 422, { "errors" => [ "The Resonator or weapon of a plan cannot change." ] } ], answer, change.inspect
    end
  end

  test "a value that is not a whole number is a 422" do
    assert_unchanged(@plan) { patch_plan @plan, { target_level: "3abc", basic_attack_node_1: "yes" } }

    assert_equal [ 422, { "errors" => [ "target_level must be a whole number.", "basic_attack_node_1 must be a whole number." ] } ], answer
  end

  test "a result the planner refuses is a 422 and leaves the plan" do
    [ { target_level: 90 }, { current_level: 85 }, { target_level: 2**64 - 1 }, { basic_attack_target: 11 }, { basic_attack_node_1: 2 } ].each do |change|
      assert_unchanged(@plan) { patch_plan @plan, change }

      assert_response :unprocessable_entity, change.inspect
      assert response.parsed_body["errors"].present?, change.inspect
    end
  end

  test "JSON that is not an object is a 422, and bad JSON a 400" do
    [ "[1]", "5", "null", "\"text\"" ].each do |body|
      assert_unchanged(@plan) { patch api_v1_plan_path(@plan), params: body, headers: json_headers }

      assert_equal [ 422, { "errors" => [ "Send a JSON object of the fields to change." ] } ], answer, body
    end
    [ "{", '{"target_level":2,"target_level":3}', "{\"\xFF\":1}" ].each do |body|
      patch api_v1_plan_path(@plan), params: body, headers: json_headers

      assert_response :bad_request, body.inspect
    end
  end

  test "deletes the plan and its share link, with no body" do
    token = @plan.share!

    delete api_v1_plan_path(@plan), headers: @headers

    assert_response :no_content
    assert_empty response.body
    assert_equal [ @weapon_plan ], @user.plans.reload.to_a
    get shared_plan_path(token)
    assert_response :not_found
  end

  test "other people's plans, guests' plans and unknown ids are a 404" do
    theirs = plan_for(User.create!(email: "plan-write-other@example.com", password: "password123"), @plan.subject)
    guests = PlanForm.new(subject_type: "Weapon", subject_id: @weapon_plan.subject_id).save(nil, "guest-token-1234")

    [ theirs.id, guests.id, 0, "abc", 10**30 ].each do |id|
      assert_no_difference "Plan.count" do
        delete "/api/v1/plans/#{id}", headers: @headers
      end
      assert_equal [ 404, { "error" => "Record not found" } ], answer, "delete #{id}"

      patch "/api/v1/plans/#{id}", params: { target_level: 20, subject_name: "Nope" }, headers: @headers, as: :json
      assert_equal [ 404, { "error" => "Record not found" } ], answer, "patch #{id}"
    end
    assert_equal 90, theirs.reload.plan_data.dig("input", "target_level")
  end

  test "a read-only key gets the same 403 whether or not the plan exists" do
    theirs = plan_for(User.create!(email: "plan-write-403@example.com", password: "password123"), @plan.subject)

    [ @plan.id, theirs.id, 0 ].each do |id|
      patch "/api/v1/plans/#{id}", params: { target_level: 20 }, headers: @read_only, as: :json
      assert_equal [ 403, { "error" => "This API key is read only" } ], answer

      delete "/api/v1/plans/#{id}", headers: @read_only
      assert_equal [ 403, { "error" => "This API key is read only" } ], answer
    end
    assert_equal 3, Plan.count
  end

  private

  def plan_for(user, subject, **attributes)
    PlanForm.new(subject_type: subject.class.name, subject_id: subject.id, **attributes).save(user, nil)
  end

  def json_headers = @headers.merge("Content-Type" => "application/json")

  def patch_plan(plan, body)
    patch api_v1_plan_path(plan), params: body.to_json, headers: json_headers
  end

  def assert_unchanged(plan)
    stored = plan.reload.attributes
    yield
    assert_equal stored, plan.reload.attributes
  end

  def answer
    [ response.status, response.parsed_body ]
  end
end
