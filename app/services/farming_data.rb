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

  # { rarity => average per run }; see DropRate.averages.
  def rates(source, type)
    @rates ||= DropRate.averages(@sol3_phase)
    @rates.fetch([ source.id, type ], {})
  end
end
