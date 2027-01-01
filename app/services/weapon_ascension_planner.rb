class WeaponAscensionPlanner < AscensionPlanner
  def initialize(weapon:, **levels)
    super(subject: weapon, **levels)
  end

  private

  def material_maps = WeaponMaterialMap.where(weapon_id: @subject.id)
  def level_costs = WeaponLevelCost.where(weapon_rarity: @subject.rarity)
  def ascension_costs = WeaponAscensionCost.where(weapon_rarity: @subject.rarity)
  def exp_item = @exp_item ||= Material.find_by!(name: "Basic Energy Core")
end
