# The game data and inventory behind one player's farming estimates, read from the
# database once. Pass the same object to several OptimizerService calls to compare
# many what-ifs without a query for each.
class FarmingData
  # inventory: a player's inventory_items; leave it out when only game data is needed.
  def initialize(sol3_phase:, inventory: InventoryItem.none)
    @sol3_phase = sol3_phase
    @inventory = inventory
  end

  # { material_id => quantity }
  def owned
    @owned ||= @inventory.pluck(:material_id, :quantity).to_h
  end

  # { material_id => Material }, sources loaded.
  def materials
    @materials ||= Material.includes(:sources).order(:id).index_by(&:id)
  end

  def of_types(types)
    @of_types ||= {}
    @of_types[types] ||= materials.values.select { |material| material.material_type.in?(types) }
  end

  # { rarity => average per run } at the newest phase with data up to the player's.
  def rates(source, type)
    all_rates.fetch([ source.id, type ], {})
  end

  private

  def all_rates
    @all_rates ||= DropRate.where(sol3_phase: ..@sol3_phase)
      .pluck(:source_id, :material_type, :sol3_phase, :rarity, :avg_quantity)
      .group_by { |source_id, type, *| [ source_id, type ] }
      .transform_values do |rows|
        newest = rows.map(&:third).max
        rows.select { |row| row.third == newest }.to_h { |row| [ row.fourth, row.fifth ] }
      end
  end
end
