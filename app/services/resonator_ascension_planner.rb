class ResonatorAscensionPlanner < AscensionPlanner
  FORTE_NODES_MAP = {
    basic_attack_node_1:         "Stat Bonus Tier 1",
    basic_attack_node_2:         "Stat Bonus Tier 2",
    resonance_skill_node_1:      "Stat Bonus Tier 1",
    resonance_skill_node_2:      "Stat Bonus Tier 2",
    forte_circuit_node_1:        "Inherent Skill Tier 1",
    forte_circuit_node_2:        "Inherent Skill Tier 2",
    resonance_liberation_node_1: "Stat Bonus Tier 1",
    resonance_liberation_node_2: "Stat Bonus Tier 2",
    intro_skill_node_1:          "Stat Bonus Tier 1",
    intro_skill_node_2:          "Stat Bonus Tier 2"
  }.freeze

  # unknown_rank has no maximum to show, so its brackets are empty.
  ERRORS = {
    no_change: "Nothing changed. Update at least one target.",
    level_range: "%{label} level invalid: %{level}. Must be 1-90.",
    level_downgrade: "Target level (%{target}) can't be less than current (%{current}).",
    rank_downgrade: "Target rank (%{target}) can't be less than current (%{current}).",
    unknown_rank: "%{label} level %{level} exceeds max for rank %{rank} ().",
    above_cap: "%{label} level %{level} exceeds max for rank %{rank} (%{max}).",
    below_rank: "Rank %{rank} needs at least level %{min}, got %{level}.",
    skill_range: "%{label} %{skill}: %{level} invalid. Must be 1-10.",
    skill_downgrade: "%{skill}: target (%{target}) < current (%{current}).",
    unknown_node: "Invalid forte node: %{node}.",
    node_state: "%{node}: state must be 0 or 1, got %{state}."
  }.freeze

  def initialize(resonator:, current_skill_levels:, target_skill_levels:, forte_node_upgrades:, **levels)
    super(subject: resonator, **levels)
    @current_skill_levels = integers(current_skill_levels)
    @target_skill_levels = integers(target_skill_levels)
    @forte_node_upgrades = integers(forte_node_upgrades)
  end

  private

  def integers(values)
    values.symbolize_keys.transform_values(&:to_i)
  end

  def validation_errors
    [ *no_change_errors, *level_range_errors, *skill_range_errors, *downgrade_errors,
      *level_cap_errors, *skill_downgrade_errors, *forte_node_errors ]
  end

  def changed?
    super || @current_skill_levels != @target_skill_levels || @forte_node_upgrades.value?(1)
  end

  def skill_range_errors
    { "Current" => @current_skill_levels, "Target" => @target_skill_levels }.flat_map do |label, skills|
      skills.reject { |_skill, level| level.between?(1, 10) }
            .map { |skill, level| error(:skill_range, label: label, skill: skill.to_s.titleize, level: level) }
    end
  end

  def skill_downgrade_errors
    @current_skill_levels.filter_map do |skill, current|
      target = @target_skill_levels[skill]
      error(:skill_downgrade, skill: skill.to_s.titleize, target: target, current: current) if target && target < current
    end
  end

  def forte_node_errors
    @forte_node_upgrades.flat_map do |node, state|
      errors = []
      errors << error(:unknown_node, node: node) unless FORTE_NODES_MAP.key?(node)
      errors << error(:node_state, node: node, state: state) unless state.in?([ 0, 1 ])
      errors
    end
  end

  def add_all_costs
    super

    @current_skill_levels.each do |skill, current|
      target = @target_skill_levels[skill]
      add_skill_costs(SkillCost.where(level: (current + 1)..target)) if target && target > current
    end

    @forte_node_upgrades.each do |node, state|
      add_skill_costs(ForteNodeCost.where(node_identifier: FORTE_NODES_MAP[node])) if state == 1
    end
  end

  # A few Resonators level skills with a different enemy drop set than they ascend
  # with; those rows have material_type "skill_enemy_drop" and must cover every rarity.
  def add_skill_costs(costs)
    own_set = @subject_materials.any? { |map| map.material_type == "skill_enemy_drop" }
    enemy_drops, others = costs.partition { |cost| own_set && cost.material_type == "enemy_drop" }

    enemy_drops.each { |cost| add_cost(cost, type: "skill_enemy_drop") }
    add_costs(others)
  end

  def material_maps = ResonatorMaterialMap.where(resonator_id: @subject.id)
  def level_costs = ResonatorLevelCost
  def ascension_costs = @subject.name.start_with?("Rover") ? RoverAscensionCost : ResonatorAscensionCost
  def exp_item = @exp_item ||= Material.find_by!(name: "Basic Resonance Potion")
end
