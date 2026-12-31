# Compares what a player owns with what their plans need, and finds what 3:1
# synthesis of spare lower-tier materials could cover.
#
# owned and required are { material_id => quantity }.
class SynthesisService
  # materials: { id => Material } when the caller already has them loaded.
  def initialize(owned, required, materials: nil)
    @owned = owned
    @required = required
    ids = @owned.keys | @required.keys
    @materials = materials ? materials.slice(*ids) : Material.where(id: ids).index_by(&:id)
  end

  def reconcile
    @reconcile ||= @required.to_h do |material_id, needed|
      material = @materials[material_id]
      owned = @owned[material_id] || 0
      satisfied = exp_item?(material) ? owned_exp_in_units_of(material) : owned
      deficit = [ needed - satisfied, 0 ].max

      [ material_id, {
        needed: needed,
        owned: owned,
        satisfied: satisfied,
        used_higher_rarity: satisfied > owned,
        deficit: deficit,
        fulfilled: deficit == 0,
        craftable_count: (craftable_count(material) if deficit > 0)
      } ]
    end
  end

  # { material_id => units } of each deficit that crafting up through every lower
  # tier can cover. Materials that crafting cannot help are left out.
  def chain_coverage
    reconcile.each_with_object({}) do |(material_id, data), coverage|
      craftable = craftable_through_tiers(@materials[material_id])
      covered = [ craftable, data[:deficit] ].min
      coverage[material_id] = covered if covered > 0
    end
  end

  private

  def exp_item?(material)
    material.material_type.in?(%w[resonator_exp weapon_exp])
  end

  # All owned EXP of this type, counted in this item. Plans always express EXP
  # requirements in rarity-2 terms.
  def owned_exp_in_units_of(material)
    return 0 unless material.rarity == 2

    same_type = @materials.values.select { |other| other.material_type == material.material_type }
    same_type.sum { |item| (@owned[item.id] || 0) * item.exp_value } / material.exp_value
  end

  # Units craftable from what is spare one tier below; nil when there are none.
  def craftable_count(material)
    lower = lower_tier(material)
    (surplus(lower) / 3).nonzero? if lower
  end

  # Crafts everything spare from the lowest tier up to this material.
  def craftable_through_tiers(material)
    lower = lower_tier(material)
    lower ? (craftable_through_tiers(lower) + surplus(lower)) / 3 : 0
  end

  def surplus(material)
    [ (@owned[material.id] || 0) - (@required[material.id] || 0), 0 ].max
  end

  # nil at the lowest tier, for materials that cannot be crafted, and when the
  # tier below is not in @materials (neither owned nor required).
  def lower_tier(material)
    return if material.item_group_id.blank?

    @by_tier ||= @materials.values.index_by { |other| [ other.item_group_id, other.rarity ] }
    @by_tier[[ material.item_group_id, material.rarity - 1 ]]
  end
end
