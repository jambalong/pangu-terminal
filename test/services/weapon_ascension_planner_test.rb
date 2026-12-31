require "test_helper"

class WeaponAscensionPlannerTest < ActiveSupport::TestCase
  setup do
    @kumokiri = Weapon.find_by!(name: "Kumokiri")
    @base_params = {
      weapon: @kumokiri,
      current_level: 1, target_level: 1,
      current_ascension_rank: 0, target_ascension_rank: 0
    }
  end

  test "raises ValidationError when nothing has changed" do
    assert_validation_error({}, "At least one target value")
  end

  test "raises ValidationError when target level is below current level" do
    assert_validation_error(
      { current_level: 40, target_level: 39, current_ascension_rank: 1, target_ascension_rank: 1 },
      "cannot be less than current level"
    )
  end

  test "raises ValidationError when target ascension rank is below current rank" do
    assert_validation_error(
      { current_level: 20, target_level: 20, current_ascension_rank: 1, target_ascension_rank: 0 },
      "greater than or equal to"
    )
  end

  test "raises ValidationError when current level is below 1" do
    assert_validation_error(
      { current_level: 0, target_level: 20 },
      "must be between (1) and (90)"
    )
  end

  test "raises ValidationError when target level exceeds 90" do
    assert_validation_error(
      { current_level: 1, target_level: 91, target_ascension_rank: 6 },
      "must be between (1) and (90)"
    )
  end

  test "raises ValidationError when current level exceeds ascension cap" do
    assert_validation_error(
      { current_level: 21, target_level: 21, current_ascension_rank: 0, target_ascension_rank: 1 },
      "exceeds max level"
    )
  end

  test "raises ValidationError when level is below ascension minimum" do
    assert_validation_error(
      { current_level: 1, target_level: 20, current_ascension_rank: 1, target_ascension_rank: 1 },
      "requires a minimum level"
    )
  end

  test "every error has its exact text, joined in a fixed order" do
    {
      {} => "At least one target value must be different from the corresponding current value to generate a plan.",
      { current_level: 0, target_level: 91, target_ascension_rank: 6 } =>
        "Current level (0) must be between (1) and (90).|Target level (91) must be between (1) and (90).|" \
        "Target level (91) exceeds max level (90) for ascension rank (6).",
      { current_level: 20, target_level: 19, current_ascension_rank: 1 } =>
        "Target level (19) cannot be less than current level (20).|" \
        "Target ascension rank value must be greater than or equal to current ascension rank value.",
      { target_level: 20, target_ascension_rank: 7 } => "Target ascension rank (7) is invalid.",
      { target_level: 20, target_ascension_rank: 2 } => "Target ascension rank (2) requires a minimum level of (40)."
    }.each do |overrides, message|
      error = assert_raises(WeaponAscensionPlanner::ValidationError) { call_planner(overrides) }
      assert_equal message, error.message
    end
  end

  test "calculates correct credit and energy core cost for leveling 1 to 20" do
    result = call_planner({ target_level: 20 })

    shell_credit_id = Material.find_by!(name: "Shell Credit").id
    basic_core_id = Material.find_by!(name: "Basic Energy Core").id

    assert_equal 15480, result[shell_credit_id]
    assert_equal 39, result[basic_core_id]
  end

  test "EXP is rounded up to whole energy cores" do
    core = Material.find_by!(name: "Basic Energy Core")
    exp = WeaponLevelCost.where(weapon_rarity: @kumokiri.rarity, level: 2).sum(:exp_required)

    assert_operator exp, :<, core.exp_value
    assert_equal 1, call_planner({ target_level: 2 })[core.id]
  end

  test "returns no energy core when level does not change" do
    result = call_planner({ current_level: 20, target_level: 20, target_ascension_rank: 1 })

    shell_credit_id = Material.find_by!(name: "Shell Credit").id
    basic_core_id = Material.find_by!(name: "Basic Energy Core").id

    assert_equal 10000, result[shell_credit_id]
    assert_equal 0, result[basic_core_id]
  end

  test "calculates correct ascension materials for rank 0 to 1" do
    result = call_planner({
      current_level: 20, target_level: 20,
      current_ascension_rank: 0, target_ascension_rank: 1
    })

    shell_credit_id = Material.find_by!(name: "Shell Credit").id
    lf_whisperin_core_id = Material.find_by!(name: "LF Whisperin Core").id

    assert_equal 10000, result[shell_credit_id]
    assert_equal 6, result[lf_whisperin_core_id]
  end

  test "calculates correct ascension materials for a Lahai Roi weapon" do
    everbright = Weapon.find_by!(name: "Everbright Polestar")
    result = WeaponAscensionPlanner.new(
      weapon: everbright,
      current_level: 40, target_level: 40,
      current_ascension_rank: 1, target_ascension_rank: 2
    ).call

    shell_credit_id = Material.find_by!(name: "Shell Credit").id
    mf_mech_core_id = Material.find_by!(name: "MF Mech Core").id
    broken_wing_polarizer_id = Material.find_by!(name: "Broken Wing Polarizer").id

    assert_equal 20000, result[shell_credit_id]
    assert_equal 6, result[mf_mech_core_id]
    assert_equal 6, result[broken_wing_polarizer_id]
  end

  test "calculates full material costs for Kumokiri 1 to 90" do
    result = call_planner({
      current_level: 1, target_level: 90,
      current_ascension_rank: 0, target_ascension_rank: 6
    })

    shell_credit_id = Material.find_by!(name: "Shell Credit").id
    basic_core_id = Material.find_by!(name: "Basic Energy Core").id
    lf_whisperin_core_id = Material.find_by!(name: "LF Whisperin Core").id
    mf_whisperin_core_id = Material.find_by!(name: "MF Whisperin Core").id
    hf_whisperin_core_id = Material.find_by!(name: "HF Whisperin Core").id
    ff_whisperin_core_id = Material.find_by!(name: "FF Whisperin Core").id
    waveworn_residue_210_id = Material.find_by!(name: "Waveworn Residue 210").id
    waveworn_residue_226_id = Material.find_by!(name: "Waveworn Residue 226").id
    waveworn_residue_235_id = Material.find_by!(name: "Waveworn Residue 235").id
    waveworn_residue_239_id = Material.find_by!(name: "Waveworn Residue 239").id

    assert_equal 1406960, result[shell_credit_id]
    assert_equal 2693, result[basic_core_id]
    assert_equal 6, result[lf_whisperin_core_id]
    assert_equal 6, result[mf_whisperin_core_id]
    assert_equal 10, result[hf_whisperin_core_id]
    assert_equal 12, result[ff_whisperin_core_id]
    assert_equal 6, result[waveworn_residue_210_id]
    assert_equal 8, result[waveworn_residue_226_id]
    assert_equal 6, result[waveworn_residue_235_id]
    assert_equal 20, result[waveworn_residue_239_id]
  end


  test "Thousandfold Deliverance uses Exoswarm Pendant and Carved Crystal materials" do
    weapon = Weapon.find_by!(name: "Thousandfold Deliverance")
    result = WeaponAscensionPlanner.call(
      weapon: weapon, current_level: 1, target_level: 90,
      current_ascension_rank: 0, target_ascension_rank: 6
    )
    by_name = result.transform_keys { |id| Material.find(id).name }

    expected = {
      "Fractured Exoswarm Pendant" => 6, "Worn Exoswarm Pendant" => 6,
      "Chipped Exoswarm Pendant" => 10, "Intact Exoswarm Pendant" => 12,
      "LF Carved Crystal" => 6, "MF Carved Crystal" => 8,
      "HF Carved Crystal" => 6, "FF Carved Crystal" => 20
    }
    assert_equal expected, by_name.slice(*expected.keys)
  end

  private

  def call_planner(overrides = {})
    params = @base_params.merge(overrides)
    WeaponAscensionPlanner.new(**params).call
  end

  def assert_validation_error(overrides, expected_message_fragment)
    error = assert_raises(WeaponAscensionPlanner::ValidationError) do
      call_planner(overrides)
    end
    assert_match expected_message_fragment, error.message
  end

  test "uses the material set of the weapon's region" do
    params = @base_params.merge(
      current_level: 1, target_level: 90, current_ascension_rank: 0, target_ascension_rank: 6
    )
    base_ids = WeaponTypeMaterial.where(weapon_type: @kumokiri.weapon_type, region: "base").pluck(:material_id)
    lahai_ids = WeaponTypeMaterial.where(weapon_type: @kumokiri.weapon_type, region: "lahai_roi").pluck(:material_id)
    base_only = base_ids - lahai_ids
    lahai_only = lahai_ids - base_ids
    assert_equal "base", @kumokiri.region

    base_output = WeaponAscensionPlanner.call(**params).keys
    assert_not_empty base_output & base_only
    assert_empty base_output & lahai_only

    @kumokiri.update!(region: "lahai_roi")
    lahai_output = WeaponAscensionPlanner.call(**params.merge(weapon: @kumokiri)).keys
    assert_not_empty lahai_output & lahai_only
    assert_empty lahai_output & base_only
  end
end
