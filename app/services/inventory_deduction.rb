# Works out what is left of an inventory after spending materials in the game.
# Nothing is saved here. It never blocks: what the inventory cannot cover is
# reported as short, because the materials were already spent in the game.
#
# - A tier that runs out is crafted 3:1 from spare lower tiers, as in the game.
# - EXP needs are given in the rarity 2 item. The smallest items are used first,
#   then any small ones that a bigger item made unnecessary are given back.
#
# Returns { left: { material_id => quantity }, short: { material_id => quantity } }.
# `left` has every needed material plus any lower tier or EXP item that was used.
class InventoryDeduction < ApplicationService
  EXP_TYPES = %w[resonator_exp weapon_exp].freeze

  def initialize(owned:, needed:)
    @owned = Hash.new(0).merge(owned)
    @needed = needed.select { |_, quantity| quantity.positive? }
  end

  def call
    @left = @owned.dup
    @short = {}

    materials = Material.where(id: @needed.keys).to_a
    exp, others = materials.partition { |material| material.material_type.in?(EXP_TYPES) }
    grouped, single = others.partition { |material| material.item_group_id.present? }

    single.each { |material| spend_directly(material) }
    spend_groups(grouped)
    exp.each { |material| spend_exp(material) }

    { left: touched, short: @short }
  end

  private

  # Everything that was needed or whose quantity changed.
  def touched
    @left.default = 0
    ids = @needed.keys | @left.keys.select { |id| @left[id] != @owned[id] }
    ids.index_with { |id| @left[id] }
  end

  # Takes what is there and returns what is still missing.
  def spend_directly(material)
    used = [ @left[material.id], @needed[material.id] ].min
    @left[material.id] -= used
    missing = @needed[material.id] - used
    @short[material.id] = missing if missing.positive?
    missing
  end

  # Direct needs of every tier come first, so only spares are crafted.
  def spend_groups(materials)
    return if materials.empty?

    tiers_by_group = Material.where(item_group_id: materials.map(&:item_group_id).uniq).group_by(&:item_group_id)

    materials.group_by(&:item_group_id).each do |group_id, needed|
      tiers = tiers_by_group[group_id].index_by(&:rarity)
      needed.sort_by(&:rarity).each { |material| spend_directly(material) }

      needed.sort_by(&:rarity).each do |material|
        next unless @short[material.id]

        crafted = [ craftable(material.rarity, tiers), @short[material.id] ].min
        craft(material.rarity, crafted, tiers)
        @short[material.id] -= crafted
        @short.delete(material.id) if @short[material.id].zero?
      end
    end
  end

  # How many of this tier the spares below it can make.
  def craftable(rarity, tiers)
    lower = tiers[rarity - 1] or return 0
    (@left[lower.id] + craftable(rarity - 1, tiers)) / 3
  end

  def craft(rarity, count, tiers)
    return if count.zero?

    lower = tiers.fetch(rarity - 1)
    from_stock = [ @left[lower.id], count * 3 ].min
    @left[lower.id] -= from_stock
    craft(rarity - 1, count * 3 - from_stock, tiers)
  end

  def spend_exp(material)
    items = Material.where(material_type: material.material_type).where("exp_value > 0").order(:exp_value).to_a
    remaining = @needed[material.id] * material.exp_value

    items.each do |item|
      break unless remaining.positive?

      used = [ @left[item.id], (remaining.to_f / item.exp_value).ceil ].min
      @left[item.id] -= used
      remaining -= used * item.exp_value
    end

    if remaining.positive?
      @short[material.id] = (remaining.to_f / material.exp_value).ceil
    else
      give_back_exp(items, -remaining)
    end
  end

  def give_back_exp(items, excess)
    items.reverse_each do |item|
      count = [ @owned[item.id] - @left[item.id], excess / item.exp_value ].min
      @left[item.id] += count
      excess -= count * item.exp_value
    end
  end
end
