class WeaponAscensionPlanner < AscensionPlanner
  ERRORS = {
    no_change: "At least one target value must be different from the corresponding current value to generate a plan.",
    level_range: "%{label} level (%{level}) must be between (1) and (90).",
    level_downgrade: "Target level (%{target}) cannot be less than current level (%{current}).",
    rank_downgrade: "Target ascension rank value must be greater than or equal to current ascension rank value.",
    unknown_rank: "%{label} ascension rank (%{rank}) is invalid.",
    above_cap: "%{label} level (%{level}) exceeds max level (%{max}) for ascension rank (%{rank}).",
    below_rank: "%{label} ascension rank (%{rank}) requires a minimum level of (%{min})."
  }.freeze

  def initialize(weapon:, **levels)
    super(subject: weapon, **levels)
  end

  private

  def material_maps = WeaponMaterialMap.where(weapon_id: @subject.id)
  def level_costs = WeaponLevelCost.where(weapon_rarity: @subject.rarity)
  def ascension_costs = WeaponAscensionCost.where(weapon_rarity: @subject.rarity)
  def exp_item = @exp_item ||= Material.find_by!(name: "Basic Energy Core")
end
