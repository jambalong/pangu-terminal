class PlanSerializer
  def initialize(plan, materials_lookup)
    @plan = plan
    @materials_lookup = materials_lookup
  end

  def to_h
    {
      id: @plan.id,
      subject_name: @plan.subject.name,
      subject_type: @plan.subject_type,
      configuration: configuration,
      requirements: requirements,
      created_at: @plan.created_at,
      updated_at: @plan.updated_at
    }
  end

  private

  def configuration
    levels = PlanForm::LEVELS.index_with { |field| input[field] }
    return levels unless @plan.subject_type == "Resonator"

    levels.merge(
      current_skill_levels: skill_levels("current_skill_levels"),
      target_skill_levels: skill_levels("target_skill_levels"),
      forte_node_upgrades: PlanForm::SKILLS.index_with { |skill| forte_nodes(skill) }
    )
  end

  # Named one by one: jsonb does not keep the order of the keys.
  def skill_levels(state)
    PlanForm::SKILLS.index_with { |skill| input[state][skill] }
  end

  def forte_nodes(skill)
    kind = skill == "forte_circuit" ? "inherent_skill" : "stat_bonus"

    [ 1, 2 ].to_h { |tier| [ "#{kind}_tier_#{tier}", input["forte_node_upgrades"]["#{skill}_node_#{tier}"] == 1 ] }
  end

  def input
    @plan.plan_data["input"]
  end

  def requirements
    @plan.plan_data["output"].each_with_object({}) do |(material_id, quantity), result|
      material = @materials_lookup[material_id.to_i]
      result[material.snake_case_name] = quantity if material
    end
  end
end
