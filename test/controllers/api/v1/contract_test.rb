require "test_helper"

# The exact status and keys, in order, of every v1 response. Clients rely on them,
# so a failure here means a client would break.
class Api::V1::ContractTest < ActionDispatch::IntegrationTest
  PLAN_KEYS = %w[id subject_name subject_type configuration requirements created_at updated_at].freeze
  WEAPON_KEYS = %w[current_level target_level current_ascension_rank target_ascension_rank].freeze
  RESONATOR_KEYS = (WEAPON_KEYS + %w[current_skill_levels target_skill_levels forte_node_upgrades]).freeze
  SKILLS = %w[basic_attack resonance_skill forte_circuit resonance_liberation intro_skill].freeze
  STAT_BONUS = %w[stat_bonus_tier_1 stat_bonus_tier_2].freeze
  INHERENT = %w[inherent_skill_tier_1 inherent_skill_tier_2].freeze

  setup do
    @user = User.create!(email: "contract@example.com", password: "password123", sol3_phase: 3)
    @headers = { "Authorization" => "Bearer #{@user.api_keys.create!(name: "Test Key", can_write: true).raw_token}" }
    @shell_credit = Material.find_by!(name: "Shell Credit")
    @lf_whisperin_core = Material.find_by!(name: "LF Whisperin Core")
    @plan = Plan.create!(
      user: @user,
      subject: Weapon.find_by!(name: "Kumokiri"),
      plan_data: {
        "input" => { "current_level" => 1, "target_level" => 20, "current_ascension_rank" => 0, "target_ascension_rank" => 1 },
        "output" => { @shell_credit.id => 25480, @lf_whisperin_core.id => 6 }
      }
    )
  end

  test "GET /plans" do
    get api_v1_plans_path, headers: @headers

    assert_response :ok
    plan = response.parsed_body.sole
    assert_equal PLAN_KEYS, plan.keys
    assert_equal WEAPON_KEYS, plan["configuration"].keys
    assert_equal({ "shell_credit" => 25480, "lf_whisperin_core" => 6 }, plan["requirements"])
  end

  test "POST /plans for a weapon" do
    post api_v1_plans_path, params: { subject_type: "Weapon", subject_name: Weapon.where.not(name: "Kumokiri").first.name }, headers: @headers, as: :json

    assert_response :created
    assert_equal PLAN_KEYS, response.parsed_body.keys
    assert_equal WEAPON_KEYS, response.parsed_body["configuration"].keys
  end

  test "POST /plans and GET /plans for a Resonator" do
    post api_v1_plans_path, params: { subject_type: "Resonator", subject_name: "Chisa" }, headers: @headers, as: :json

    assert_response :created
    created = response.parsed_body
    get api_v1_plans_path, headers: @headers

    [ created, response.parsed_body.find { |plan| plan["subject_type"] == "Resonator" } ].each do |plan|
      assert_equal PLAN_KEYS, plan.keys
      configuration = plan["configuration"]
      assert_equal RESONATOR_KEYS, configuration.keys
      assert_equal SKILLS, configuration["current_skill_levels"].keys
      assert_equal SKILLS, configuration["target_skill_levels"].keys
      assert_equal SKILLS, configuration["forte_node_upgrades"].keys
      configuration["forte_node_upgrades"].each do |skill, nodes|
        assert_equal(skill == "forte_circuit" ? INHERENT : STAT_BONUS, nodes.keys, skill)
      end
    end
  end

  test "GET /plans/:id/reconciliation" do
    get reconciliation_api_v1_plan_path(@plan), headers: @headers

    assert_response :ok
    assert_equal %w[lf_whisperin_core shell_credit], response.parsed_body.keys.sort
    response.parsed_body.each_value do |entry|
      assert_equal %w[needed owned satisfied deficit fulfilled higher_rarity_contributed can_synthesize], entry.keys
    end
  end

  test "GET /plans/:id/waveplate-summary" do
    get waveplate_summary_api_v1_plan_path(@plan), headers: @headers

    assert_response :ok
    assert_includes response.parsed_body.keys, "shell_credit"
    response.parsed_body.each_value do |entry|
      assert_equal %w[deficit source_type sources estimated_runs waveplate_cost], entry.keys
    end
  end

  test "GET /plans/:id/waveplate-summary with nothing missing" do
    @user.inventory_item_for(@shell_credit).update!(quantity: 25480)
    @user.inventory_item_for(@lf_whisperin_core).update!(quantity: 6)

    get waveplate_summary_api_v1_plan_path(@plan), headers: @headers

    assert_response :ok
    assert_equal({}, response.parsed_body)
  end

  test "GET /inventory" do
    @user.inventory_item_for(@shell_credit).update!(quantity: 100)

    get api_v1_inventory_index_path, headers: @headers

    assert_response :ok
    assert_equal Material.all.map(&:snake_case_name).sort, response.parsed_body.keys.sort
    assert_equal 100, response.parsed_body["shell_credit"]
    assert_equal 0, response.parsed_body["lf_whisperin_core"]
    assert response.parsed_body.values.all?(Integer)
  end

  test "GET /materials" do
    get api_v1_materials_path, headers: @headers

    assert_response :ok
    assert_equal Material.count, response.parsed_body.size
    response.parsed_body.each do |material|
      assert_equal %w[material_key display_name rarity material_type sources], material.keys
    end
    sources = response.parsed_body.flat_map { |material| material["sources"] }
    assert_not_empty sources
    sources.each { |source| assert_equal %w[name source_type waveplate_cost location region], source.keys }
  end

  test "PATCH /profile" do
    patch api_v1_profile_path, params: { sol3_phase: 5 }, headers: @headers, as: :json

    assert_response :ok
    assert_equal({ "sol3_phase" => 5 }, response.parsed_body)
  end

  test "an unknown path without a key" do
    get "/api/v1/nope"

    assert_response :not_found
    assert_equal({ "error" => "Record not found" }, response.parsed_body)
  end
end
