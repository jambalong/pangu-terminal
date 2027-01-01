module PlansHelper
  def forte_configs(resonator = nil)
    forte_icons = resonator&.forte_icons || {}
    skill_icons = forte_icons["skill_icons"] || {}
    stat_icons  = forte_icons["stat_icons"]  || {}

    [
      { label: "Basic Attack", key: "basic_attack", skill_icon: skill_icons["basic_attack"], stat_icon: stat_icons["stat_a"] },
      { label: "Resonance Skill", key: "resonance_skill", skill_icon: skill_icons["resonance_skill"], stat_icon: stat_icons["stat_b"] },
      { label: "Forte Circuit", key: "forte_circuit", skill_icon: skill_icons["forte_circuit"], inherent: true,  inherent_1_icon: skill_icons["inherent_skill_1"], inherent_2_icon: skill_icons["inherent_skill_2"] },
      { label: "Resonance Liberation", key: "resonance_liberation", skill_icon: skill_icons["resonance_liberation"], stat_icon: stat_icons["stat_b"] },
      { label: "Intro Skill", key: "intro_skill", skill_icon: skill_icons["intro_skill"], stat_icon: stat_icons["stat_a"] }
    ]
  end

  # "Forte Circuit: Inherent Skill Tier 1" for "forte_circuit_node_1".
  def level_up_node_name(node)
    skill = node.delete_suffix("_node_1").delete_suffix("_node_2")
    "#{skill.titleize}: #{ResonatorAscensionPlanner::FORTE_NODES_MAP.fetch(node.to_sym)}"
  end

  def sorted_plan_materials(output_hash, materials_lookup)
    output_hash.sort_by { |material_id, _| materials_lookup[material_id.to_i].sort_key }
  end
end
