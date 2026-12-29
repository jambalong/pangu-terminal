# Shared by the planners. A cost whose material is not mapped means the game data is
# incomplete: raise in development and tests, log in production so a visitor still
# gets the rest of the plan. Never drop it quietly.
module MissingMaterialReporting
  private

  def add_cost(subject, material_id, cost)
    if material_id
      @materials_totals[material_id] += cost.quantity
    else
      report_missing_material("No material for #{subject.name}: #{cost.material_type} rarity #{cost.rarity}")
    end
  end

  # Several costs share a slot; one report per slot is enough.
  def report_missing_material(message)
    @reported_missing_materials ||= Set.new
    return unless @reported_missing_materials.add?(message)

    Rails.logger.error("#{self.class.name}: #{message}")
    Rails.error.unexpected(message)
  end
end
