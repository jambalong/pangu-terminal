require "test_helper"

class ResonatorAscensionPlannerTest < ActiveSupport::TestCase
  setup do
    @chisa = Resonator.find_by!(name: "Chisa")
    @base_params = {
      resonator: @chisa,
      current_level: 1, target_level: 1,
      current_ascension_rank: 0, target_ascension_rank: 0,
      current_skill_levels: {
        basic_attack: 1, resonance_skill: 1,
        forte_circuit: 1, resonance_liberation: 1, intro_skill: 1
      },
      target_skill_levels: {
        basic_attack: 1, resonance_skill: 1,
        forte_circuit: 1, resonance_liberation: 1, intro_skill: 1
      },
      forte_node_upgrades: {
        basic_attack_node_1: 0, basic_attack_node_2: 0,
        resonance_skill_node_1: 0, resonance_skill_node_2: 0,
        forte_circuit_node_1: 0, forte_circuit_node_2: 0,
        resonance_liberation_node_1: 0, resonance_liberation_node_2: 0,
        intro_skill_node_1: 0, intro_skill_node_2: 0
      }
    }
  end

  # The API answers create and update with the requirements in this order.
  test "materials come in the order of the cost steps: levels, ascension, skills" do
    result = ResonatorAscensionPlanner.call(**@base_params, target_level: 40, target_ascension_rank: 2,
      target_skill_levels: @base_params[:target_skill_levels].merge(basic_attack: 2))

    names = Material.find(result.keys).map(&:name)

    assert_equal [ "Shell Credit", "Basic Resonance Potion" ], names.first(2)
    assert_equal [ "Abyssal Husk", "LF Polygon Core", "MF Polygon Core", "Summer Flower" ], names[2..-2].sort
    assert_equal "Waveworn Residue 210", names.last
  end

  test "raises ValidationError when nothing has changed" do
    assert_validation_error({}, "Nothing changed")
  end

  test "raises ValidationError when target level is below current level" do
    assert_validation_error(
      { current_level: 20, target_level: 19 },
      "Target level"
    )
  end

  test "raises ValidationError when target ascension rank is below current rank" do
    assert_validation_error(
      { current_level: 20, target_level: 20, current_ascension_rank: 1 },
      "Target rank"
    )
  end

  test "raises ValidationError when current level is below 1" do
    assert_validation_error(
      { current_level: 0, target_level: 20, target_ascension_rank: 0 },
      "level must be 1 to 90"
    )
  end

  test "raises ValidationError when target level is above 90" do
    assert_validation_error(
      { current_level: 1, target_level: 91, target_ascension_rank: 6 },
      "level must be 1 to 90"
    )
  end

  test "raises ValidationError when current skill level is below 1" do
    assert_validation_error(
      { current_skill_levels: { basic_attack: 0 } },
      "must be 1 to 10"
    )
  end

  test "raises ValidationError when target skill level is above 10" do
    assert_validation_error(
      { target_skill_levels: { basic_attack: 11 } },
      "must be 1 to 10"
    )
  end

  test "raises ValidationError when target skill level is below current skill level" do
    assert_validation_error(
      {
        current_skill_levels: { basic_attack: 10 },
        target_skill_levels: { basic_attack: 1 }
      },
      "Target Basic Attack"
    )
  end

  test "raises ValidationError when current level is above ascension cap" do
    assert_validation_error(
      { current_level: 21, target_level: 21, target_ascension_rank: 1 },
      "above the maximum"
    )
  end

  test "raises ValidationError when level is below ascension minimum" do
    assert_validation_error(
      { current_level: 1, target_level: 20, current_ascension_rank: 1, target_ascension_rank: 1 },
      "must be at least"
    )
  end

  test "raises ValidationError when forte node key is invalid" do
    assert_validation_error(
      { target_level: 20, forte_node_upgrades: { invalid_node: 1 } },
      "Unknown Forte node"
    )
  end

  test "raises ValidationError when forte node state is not 0 or 1" do
    assert_validation_error(
      { target_level: 20, forte_node_upgrades: { basic_attack_node_1: 7 } },
      "must be 0 or 1"
    )
  end

  test "every error has its exact text, joined in a fixed order" do
    {
      {} => "Nothing changed. Update at least one target.",
      { current_level: 0, target_level: 91, target_ascension_rank: 6 } =>
        "Current level must be 1 to 90, got 0.|Target level must be 1 to 90, got 91.|Target level 91 is above the maximum for rank 6 (90).",
      { current_level: 20, target_level: 19, current_ascension_rank: 1 } =>
        "Target level (19) can't be lower than current level (20).|Target rank (0) can't be lower than current rank (1).",
      { target_level: 20, target_ascension_rank: 7 } => "Target rank must be 0 to 6, got 7.",
      { target_level: 20, target_ascension_rank: 2 } => "Target level must be at least 40 for rank 2, got 20.",
      { current_skill_levels: { basic_attack: 11 }, target_skill_levels: { basic_attack: 0 } } =>
        "Current Basic Attack must be 1 to 10, got 11.|Target Basic Attack must be 1 to 10, got 0.|Target Basic Attack (0) can't be lower than current (11).",
      { target_level: 2, forte_node_upgrades: { invalid_node: 7 } } =>
        "Unknown Forte node: invalid_node.|Forte node invalid_node must be 0 or 1, got 7."
    }.each do |overrides, message|
      error = assert_raises(ResonatorAscensionPlanner::ValidationError) { call_planner(overrides) }
      assert_equal message, error.message
    end
  end

  test "calculates correct credit and potion for leveling 1 to 20" do
    result = call_planner({ target_level: 20 })

    shell_credit_id = Material.find_by!(name: "Shell Credit").id
    basic_potion_id = Material.find_by!(name: "Basic Resonance Potion").id

    assert_equal 11652, result[shell_credit_id]
    assert_equal 34, result[basic_potion_id]
  end

  test "EXP is rounded up to whole potions so a plan never comes up short" do
    potion = Material.find_by!(name: "Basic Resonance Potion")

    # level range => [ EXP in the seeded cost rows, potions worth 1,000 each ]
    { [ 1, 2 ] => [ 400, 1 ], [ 1, 20 ] => [ 33_300, 34 ] }.each do |(from, to), (exp, potions)|
      assert_equal exp, ResonatorLevelCost.where(level: (from + 1)..to).sum(:exp_required)
      result = call_planner({ current_level: from, target_level: to })
      assert_equal potions, result[potion.id], "level #{from} to #{to}"
    end
  end

  test "returns no exp potion when level does not change" do
    result = call_planner({ current_level: 20, target_level: 20, target_ascension_rank: 1 })

    shell_credit_id = Material.find_by!(name: "Shell Credit").id
    basic_potion_id = Material.find_by!(name: "Basic Resonance Potion").id

    assert_equal 5000, result[shell_credit_id]
    assert_equal 0, result[basic_potion_id]
  end

  test "calculates correct ascension materials for rank 0 to 1" do
    result = call_planner({ current_level: 20, target_level: 20, target_ascension_rank: 1 })

    shell_credit_id = Material.find_by!(name: "Shell Credit").id
    polygon_core_id = Material.find_by!(name: "LF Polygon Core").id

    assert_equal 5000, result[shell_credit_id]
    assert_equal 4, result[polygon_core_id]
  end

  test "calculates correct ascension materials for rank 0 to 6" do
    result = call_planner({ current_level: 1, target_level: 90, target_ascension_rank: 6 })

    shell_credit_id = Material.find_by!(name: "Shell Credit").id
    lf_polygon_core_id = Material.find_by!(name: "LF Polygon Core").id
    mf_polygon_core_id = Material.find_by!(name: "MF Polygon Core").id
    hf_polygon_core_id = Material.find_by!(name: "HF Polygon Core").id
    ff_polygon_core_id = Material.find_by!(name: "FF Polygon Core").id
    abyssal_husk_id = Material.find_by!(name: "Abyssal Husk").id
    summer_flower_id = Material.find_by!(name: "Summer Flower").id

    assert_equal 1023282, result[shell_credit_id]
    assert_equal 46, result[abyssal_husk_id]
    assert_equal 60, result[summer_flower_id]
    assert_equal 4, result[lf_polygon_core_id]
    assert_equal 12, result[mf_polygon_core_id]
    assert_equal 12, result[hf_polygon_core_id]
    assert_equal 4, result[ff_polygon_core_id]
  end

  test "calculates correct skill costs for one skill one level" do
    result = call_planner({
      current_level: 1, target_level: 1,
      current_ascension_rank: 0, target_ascension_rank: 0,
      current_skill_levels: { basic_attack: 1, resonance_skill: 1, forte_circuit: 1, resonance_liberation: 1, intro_skill: 1 },
      target_skill_levels: { basic_attack: 2, resonance_skill: 1, forte_circuit: 1, resonance_liberation: 1, intro_skill: 1 }
    })

    shell_credit_id = Material.find_by!(name: "Shell Credit").id
    lf_polygon_core_id = Material.find_by!(name: "LF Polygon Core").id
    waveworn_residue_210_id = Material.find_by!(name: "Waveworn Residue 210").id

    assert_equal 1500, result[shell_credit_id]
    assert_equal 2, result[lf_polygon_core_id]
    assert_equal 2, result[waveworn_residue_210_id]
  end

  test "calculates correct skill costs for all skills 1 to 10" do
    result = call_planner({
      current_level: 1, target_level: 1,
      current_ascension_rank: 0, target_ascension_rank: 0,
      current_skill_levels: { basic_attack: 1, resonance_skill: 1, forte_circuit: 1, resonance_liberation: 1, intro_skill: 1 },
      target_skill_levels: { basic_attack: 10, resonance_skill: 10, forte_circuit: 10, resonance_liberation: 10, intro_skill: 10 }
    })

    shell_credit_id = Material.find_by!(name: "Shell Credit").id
    lf_polygon_core_id = Material.find_by!(name: "LF Polygon Core").id
    mf_polygon_core_id = Material.find_by!(name: "MF Polygon Core").id
    hf_polygon_core_id = Material.find_by!(name: "HF Polygon Core").id
    ff_polygon_core_id = Material.find_by!(name: "FF Polygon Core").id
    waveworn_residue_210_id = Material.find_by!(name: "Waveworn Residue 210").id
    waveworn_residue_226_id = Material.find_by!(name: "Waveworn Residue 226").id
    waveworn_residue_235_id = Material.find_by!(name: "Waveworn Residue 235").id
    waveworn_residue_239_id = Material.find_by!(name: "Waveworn Residue 239").id
    when_irises_bloom_id = Material.find_by!(name: "When Irises Bloom").id

    assert_equal 1400000, result[shell_credit_id]
    assert_equal 25, result[lf_polygon_core_id]
    assert_equal 25, result[mf_polygon_core_id]
    assert_equal 25, result[hf_polygon_core_id]
    assert_equal 45, result[ff_polygon_core_id]
    assert_equal 25, result[waveworn_residue_210_id]
    assert_equal 25, result[waveworn_residue_226_id]
    assert_equal 40, result[waveworn_residue_235_id]
    assert_equal 55, result[waveworn_residue_239_id]
    assert_equal 20, result[when_irises_bloom_id]
  end

  test "calculates correct forte node costs for a single node enabled" do
    result = call_planner({
      current_level: 1, target_level: 1,
      current_ascension_rank: 0, target_ascension_rank: 0,
      forte_node_upgrades: { basic_attack_node_1: 1 }
    })

    shell_credit_id = Material.find_by!(name: "Shell Credit").id
    hf_polygon_core_id = Material.find_by!(name: "HF Polygon Core").id
    waveworn_residue_235_id = Material.find_by!(name: "Waveworn Residue 235").id

    assert_equal 50000, result[shell_credit_id]
    assert_equal 3, result[hf_polygon_core_id]
    assert_equal 3, result[waveworn_residue_235_id]
  end

  test "calculates correct forte node costs when no nodes are enabled" do
    result = call_planner({
      current_level: 1, target_level: 20,
      current_ascension_rank: 0, target_ascension_rank: 0,
      forte_node_upgrades: {}
    })

    hf_polygon_core_id = Material.find_by!(name: "HF Polygon Core").id
    waveworn_residue_235_id = Material.find_by!(name: "Waveworn Residue 235").id

    assert_equal 0, result[hf_polygon_core_id]
    assert_equal 0, result[waveworn_residue_235_id]
  end

  test "calculates correct ascension materials for a Lahai Roi resonator" do
    aemeath = Resonator.find_by!(name: "Aemeath")
    result = ResonatorAscensionPlanner.new(
      resonator: aemeath,
      current_level: 20, target_level: 20,
      current_ascension_rank: 0, target_ascension_rank: 1,
      current_skill_levels: { basic_attack: 1 },
      target_skill_levels: { basic_attack: 2 },
      forte_node_upgrades: {}
    ).call

    shell_credit_id = Material.find_by!(name: "Shell Credit").id
    lf_exoswarm_core_id = Material.find_by!(name: "LF Exoswarm Core").id
    broken_wing_polarizer_id = Material.find_by!(name: "Broken Wing Polarizer").id

    assert_equal 6500, result[shell_credit_id]
    assert_equal 6, result[lf_exoswarm_core_id]
    assert_equal 2, result[broken_wing_polarizer_id]
  end

  test "calculates full material costs for Chisa 1 to 90 all skills and forte nodes" do
    result = call_planner({
      current_level: 1, target_level: 90,
      current_ascension_rank: 0, target_ascension_rank: 6,
      current_skill_levels: {
        basic_attack: 1, resonance_skill: 1,
        forte_circuit: 1, resonance_liberation: 1, intro_skill: 1
      },
      target_skill_levels: {
        basic_attack: 10, resonance_skill: 10,
        forte_circuit: 10, resonance_liberation: 10, intro_skill: 10
      },
      forte_node_upgrades: {
        basic_attack_node_1: 1, basic_attack_node_2: 1,
        resonance_skill_node_1: 1, resonance_skill_node_2: 1,
        forte_circuit_node_1: 1, forte_circuit_node_2: 1,
        resonance_liberation_node_1: 1, resonance_liberation_node_2: 1,
        intro_skill_node_1: 1, intro_skill_node_2: 1
      }
    })

    shell_credit_id = Material.find_by!(name: "Shell Credit").id
    basic_potion_id = Material.find_by!(name: "Basic Resonance Potion").id
    lf_polygon_core_id = Material.find_by!(name: "LF Polygon Core").id
    mf_polygon_core_id = Material.find_by!(name: "MF Polygon Core").id
    hf_polygon_core_id = Material.find_by!(name: "HF Polygon Core").id
    ff_polygon_core_id = Material.find_by!(name: "FF Polygon Core").id
    abyssal_husk_id = Material.find_by!(name: "Abyssal Husk").id
    summer_flower_id = Material.find_by!(name: "Summer Flower").id
    waveworn_residue_210_id = Material.find_by!(name: "Waveworn Residue 210").id
    waveworn_residue_226_id = Material.find_by!(name: "Waveworn Residue 226").id
    waveworn_residue_235_id = Material.find_by!(name: "Waveworn Residue 235").id
    waveworn_residue_239_id = Material.find_by!(name: "Waveworn Residue 239").id
    when_irises_bloom_id = Material.find_by!(name: "When Irises Bloom").id

    assert_equal 3053282, result[shell_credit_id]
    assert_equal 2438, result[basic_potion_id]
    assert_equal 46, result[abyssal_husk_id]
    assert_equal 60, result[summer_flower_id]
    assert_equal 29, result[lf_polygon_core_id]
    assert_equal 40, result[mf_polygon_core_id]
    assert_equal 52, result[hf_polygon_core_id]
    assert_equal 61, result[ff_polygon_core_id]
    assert_equal 25, result[waveworn_residue_210_id]
    assert_equal 28, result[waveworn_residue_226_id]
    assert_equal 55, result[waveworn_residue_235_id]
    assert_equal 67, result[waveworn_residue_239_id]
    assert_equal 26, result[when_irises_bloom_id]
  end

  private

  def call_planner(overrides = {})
    params = @base_params.merge(overrides)
    ResonatorAscensionPlanner.new(**params).call
  end

  def assert_validation_error(overrides, expected_message_fragment)
    error = assert_raises(ResonatorAscensionPlanner::ValidationError) do
      call_planner(overrides)
    end
    assert_match expected_message_fragment, error.message
  end

  test "uses the material set of the resonator's region" do
    # Skill leveling is what consumes the weapon-type (forgery) materials.
    params = @base_params.merge(
      current_level: 1, target_level: 90, current_ascension_rank: 0, target_ascension_rank: 6,
      target_skill_levels: {
        basic_attack: 10, resonance_skill: 10, forte_circuit: 10, resonance_liberation: 10, intro_skill: 10
      }
    )
    base_ids = WeaponTypeMaterial.where(weapon_type: @chisa.weapon_type, region: "base").pluck(:material_id)
    lahai_ids = WeaponTypeMaterial.where(weapon_type: @chisa.weapon_type, region: "lahai_roi").pluck(:material_id)
    base_only = base_ids - lahai_ids
    lahai_only = lahai_ids - base_ids
    assert_equal "base", @chisa.region

    base_output = ResonatorAscensionPlanner.call(**params).keys
    assert_not_empty base_output & base_only
    assert_empty base_output & lahai_only

    @chisa.update!(region: "lahai_roi")
    lahai_output = ResonatorAscensionPlanner.call(**params.merge(resonator: @chisa)).keys
    assert_not_empty lahai_output & lahai_only
    assert_empty lahai_output & base_only
  end
end
