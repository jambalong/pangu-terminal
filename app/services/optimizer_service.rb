# Compares the requirements of one or more plans to a user's inventory and
# estimates the farming needed to close each deficit. Several plans (the whole
# account, or a chosen set) are summed first, so a material wanted by two plans
# is farmed once. Returns the data the optimizer views render.
class OptimizerService < ApplicationService
  def initialize(user:, plans: nil, plan: nil)
    @user = user
    @plans = Array(plans || plan)
  end

  def call
    needed = needed_materials
    owned = @user.inventory_items.index_by(&:material_id).transform_values(&:quantity)
    synthesis = SynthesisService.new(owned, needed)
    deficits = synthesis.reconcile.select { |_material_id, data| data[:deficit] > 0 }
    materials = Material.includes(:sources).where(id: deficits.keys).index_by(&:id)

    results = materials.each_with_object({}) do |(material_id, material), memo|
      deficit = deficits[material_id][:deficit]
      memo[material_id] = {
        material: material,
        deficit: deficit,
        sources: DropRateService.call(material, deficit, @user.sol3_phase)
      }
    end

    { results: results, chain_coverage: synthesis.chain_coverage, totals: source_totals(results) }
  end

  private

  def needed_materials
    @plans.each_with_object(Hash.new(0)) do |plan, totals|
      (plan.plan_data["output"] || {}).each { |material_id, quantity| totals[material_id.to_i] += quantity }
    end
  end

  # Each material is farmed at one source, even when several drop it. Materials of
  # one type from one source drop in the same runs, so the longest one decides.
  # Different types there are different runs (Shell Credit, Resonator EXP and
  # Weapon EXP are separate simulations), so those add up.
  def source_totals(results)
    farmable = results.values.select { |data| data[:sources].any? }
    runs = {}

    # Fewest choices first, so a material with alternatives can join a run already needed.
    farmable.sort_by { |data| data[:sources].size }.each do |data|
      type = data[:material].material_type
      name = data[:sources].keys.find { |source_name| runs.key?([ type, source_name ]) } ||
        data[:sources].min_by { |_source_name, source| source[:waveplate_cost] }.first
      source = data[:sources][name]

      runs[[ type, name ]] = [ runs[[ type, name ]], source ].compact.max_by { |entry| entry[:estimated_runs] }
    end

    { total_runs: runs.values.sum { |source| source[:estimated_runs] },
      total_wp: runs.values.sum { |source| source[:waveplate_cost] } }
  end
end
