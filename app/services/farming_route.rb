# The runs that close a set of material deficits, counting everything each run gives.
#
# 1. Boss, weekly and forgery runs come first, because nothing else drops their
#    materials. A forgery set is one farm: the fewest runs that cover all its
#    rarities once lower ones are crafted 3:1 into higher ones, spares included.
# 2. Those runs also give Shell Credit and EXP, which is taken off the need.
# 3. Simulation runs are added only for what is left.
#
# Crafting is free (checked in game by the owner on 2026-12-29). Left out, so estimates
# stay on the safe side: the little Shell Credit that EXP simulations give.
class FarmingRoute < ApplicationService
  FORGERY_TYPE = "forgery_drop"
  SIMULATION_TYPES = %w[credit resonator_exp weapon_exp].freeze
  CRAFT_RATIO = 3

  # One place to farm. `runs` is 0 when spare materials or other runs already cover it.
  # `extras` is what the runs also give; `bonus` is what other runs give of these materials.
  Stop = Data.define(:source, :material_type, :runs, :extras, :bonus) do
    def waveplates = runs * source.waveplate_cost
  end

  # needed and owned: { material_id => quantity }; deficits: { Material => quantity still missing }.
  def initialize(needed:, owned:, deficits:, sol3_phase:)
    @needed = needed
    @owned = owned
    @deficits = deficits
    @sol3_phase = sol3_phase
  end

  # stops: every place to farm once. by_material: { material_id => Stop }.
  # locked_ids: materials with a source that cannot be farmed or crafted at this SOL3 phase.
  # sources_for: { material_id => every source that works for it }.
  def call
    @by_material = {}
    @locked_ids = []

    farmable = @deficits.keys.select { |material| material.sources.any? }
    simulated, rest = farmable.partition { |material| material.material_type.in?(SIMULATION_TYPES) }
    forged, bosses = rest.partition { |material| material.material_type == FORGERY_TYPE }

    add_boss_stops(bosses)
    add_forgery_stops(forged)
    add_simulation_stops(simulated)

    { stops: @by_material.values.uniq, by_material: @by_material, locked_ids: @locked_ids,
      sources_for: farmable.to_h { |material| [ material.id, usable_sources(material) ] } }
  end

  private

  def add_boss_stops(materials)
    droppable, locked = materials.partition { |material| usable_sources(material).any? }
    @locked_ids.concat(locked.map(&:id))

    droppable.group_by { |material| [ usable_sources(material).first, material.material_type ] }.each do |(source, type), group|
      runs = group.map { |material| runs_for(@deficits[material], rates(source, type)[material.rarity]) }.max
      add_stop(group, source, type, runs)
    end
  end

  def add_forgery_stops(materials)
    materials.group_by(&:item_group_id).each do |group_id, group|
      set = forgery_sets.fetch(group_id)
      source = usable_sources(group.first).first
      drops = source ? rates(source, FORGERY_TYPE) : {}
      short = short_rarities(set, drops, 0)

      if short.empty?
        add_stop(group, source || group.first.sources.first, FORGERY_TYPE, 0)
      elsif drops.keys.any? { |rarity| rarity <= short.min }
        runs = (1..).bsearch { |count| short_rarities(set, drops, count).empty? }
        add_stop(group, source, FORGERY_TYPE, runs)
      else
        locked, craftable = group.partition { |material| short.include?(material.rarity) }
        @locked_ids.concat(locked.map(&:id))
        add_stop(craftable, group.first.sources.first, FORGERY_TYPE, 0)
      end
    end
  end

  # Rarities still missing after `runs` runs, crafting each rarity's leftovers into the next.
  def short_rarities(set, drops, runs)
    crafted = 0
    set.sort_by(&:rarity).filter_map do |material|
      left = @owned.fetch(material.id, 0) + runs * drops.fetch(material.rarity, 0) + crafted - @needed.fetch(material.id, 0)
      crafted = left.negative? ? 0 : (left / CRAFT_RATIO).floor
      material.rarity if left.negative?
    end
  end

  def add_simulation_stops(materials)
    earned = @by_material.values.uniq.each_with_object(Hash.new(0)) do |stop, totals|
      SIMULATION_TYPES.each { |type| totals[type] += stop.runs * value_per_run(stop.source, type) }
    end

    materials.group_by(&:material_type).each do |type, group|
      source = usable_sources(group.first).first
      next @locked_ids.concat(group.map(&:id)) unless source

      value = group.sum { |material| @deficits[material] * unit_value(material) }
      runs = runs_for([ value - earned[type], 0 ].max, value_per_run(source, type))
      add_stop(group, source, type, runs, bonus: earned[type])
    end
  end

  def add_stop(materials, source, type, runs, bonus: 0)
    extras = type.in?(SIMULATION_TYPES) ? {} : extras_from(source, runs)
    stop = Stop.new(source: source, material_type: type, runs: runs, extras: extras, bonus: bonus)
    materials.each { |material| @by_material[material.id] = stop }
  end

  # { Material => whole number of items } the runs give besides what they are farmed for.
  def extras_from(source, runs)
    simulation_materials.filter_map do |material|
      quantity = (runs * rates(source, material.material_type).fetch(material.rarity, 0)).floor
      [ material, quantity ] if quantity.positive?
    end.to_h
  end

  # Shell Credit counts as itself; EXP items count as the EXP they hold.
  def value_per_run(source, type)
    rates(source, type).sum do |rarity, quantity|
      quantity * unit_value(simulation_materials.find { |material| material.material_type == type && material.rarity == rarity })
    end
  end

  def unit_value(material)
    material.material_type == "credit" ? 1 : material.exp_value
  end

  def runs_for(quantity, per_run)
    (quantity / per_run).ceil.to_i
  end

  def usable_sources(material)
    material.sources.sort_by(&:id).select do |source|
      drops = rates(source, material.material_type)
      material.material_type.in?([ FORGERY_TYPE, *SIMULATION_TYPES ]) ? drops.any? : drops.key?(material.rarity)
    end
  end

  # { rarity => average per run } at the newest phase with data up to the player's.
  def rates(source, type)
    all_rates.fetch([ source.id, type ], {})
  end

  def all_rates
    @all_rates ||= DropRate.where(source_id: @deficits.keys.flat_map { |material| material.sources.map(&:id) }.uniq)
      .where(sol3_phase: ..@sol3_phase).group_by { |rate| [ rate.source_id, rate.material_type ] }
      .transform_values do |rows|
        newest = rows.map(&:sol3_phase).max
        rows.select { |rate| rate.sol3_phase == newest }.to_h { |rate| [ rate.rarity, rate.avg_quantity ] }
      end
  end

  def forgery_sets
    group_ids = @deficits.keys.select { |material| material.material_type == FORGERY_TYPE }.map(&:item_group_id)
    @forgery_sets ||= Material.where(material_type: FORGERY_TYPE, item_group_id: group_ids.uniq).group_by(&:item_group_id)
  end

  def simulation_materials
    @simulation_materials ||= Material.where(material_type: SIMULATION_TYPES).order(:id).to_a
  end
end
