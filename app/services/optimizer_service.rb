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
    missing = synthesis.reconcile.select { |_material_id, data| data[:deficit] > 0 }
    deficits = Material.includes(:sources).where(id: missing.keys).index_with { |material| missing[material.id][:deficit] }
    route = FarmingRoute.call(needed: needed, owned: owned, deficits: deficits, sol3_phase: @user.sol3_phase)

    {
      results: deficits.to_h { |material, deficit| [ material.id, result_for(material, deficit, route) ] },
      chain_coverage: synthesis.chain_coverage,
      totals: { total_runs: route[:stops].sum(&:runs), total_wp: route[:stops].sum(&:waveplates) },
      weekly_runs: route[:stops].select { |stop| stop.source.source_type == "weekly_challenge" }.sum(&:runs),
      locked_count: route[:locked_ids].size,
      places: places(route)
    }
  end

  private

  # Each place to farm once, with the materials it is farmed for.
  def places(route)
    route[:by_material].group_by { |_material_id, stop| stop }
      .map { |stop, entries| { stop: stop, material_ids: entries.map(&:first) } }
  end

  def needed_materials
    @plans.each_with_object(Hash.new(0)) do |plan, totals|
      (plan.plan_data["output"] || {}).each { |material_id, quantity| totals[material_id.to_i] += quantity }
    end
  end

  # `sources` lists every place that works; the runs are the same whichever is used.
  def result_for(material, deficit, route)
    stop = route[:by_material][material.id]
    return { material: material, deficit: deficit, sources: {} } unless stop

    sources = route[:sources_for][material.id].presence || [ stop.source ]
    {
      material: material,
      deficit: deficit,
      extras: stop.extras,
      from_other_runs: (stop.bonus / [ material.exp_value, 1 ].max).floor,
      sources: sources.to_h do |source|
        [ source.name, { estimated_runs: stop.runs, waveplate_cost: stop.waveplates,
                         waveplate_cost_per_run: source.waveplate_cost, source_type: source.source_type } ]
      end
    }
  end
end
