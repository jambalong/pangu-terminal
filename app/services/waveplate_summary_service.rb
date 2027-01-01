# What one plan still needs, each material on its own: the runs of one place that would
# cover it. The API documents these numbers, so what other runs give is not counted
# here; FarmingRoute does that for the optimizer.
class WaveplateSummaryService < ApplicationService
  def initialize(plan, sol3_phase, inventory)
    @plan = plan
    @inventory = inventory
    @data = FarmingData.new(sol3_phase: sol3_phase)
  end

  def call
    needed = (@plan.plan_data["output"] || {}).transform_keys(&:to_i)
    reconciled = SynthesisService.new(@inventory, needed, materials: @data.materials).reconcile

    @data.materials.slice(*needed.keys.sort).values.each_with_object({}) do |material, summary|
      deficit = reconciled[material.id][:deficit]
      sources = material.sources.sort_by(&:id).select { |source| per_run(source, material).positive? }
      next if deficit.zero? || sources.empty?

      runs = (deficit / per_run(sources.first, material)).ceil
      summary[material.snake_case_name] = {
        deficit: deficit,
        source_type: sources.first.source_type,
        sources: sources.map(&:name),
        estimated_runs: runs,
        waveplate_cost: runs * sources.first.waveplate_cost
      }
    end
  end

  private

  # How many of the material one run gives. EXP items of every rarity count, by the EXP they hold.
  def per_run(source, material)
    rates = @data.rates(source, material.material_type)
    return rates.fetch(material.rarity, 0) if material.exp_value.zero?

    exp = @data.of_types([ material.material_type ]).to_h { |item| [ item.rarity, item.exp_value ] }
    rates.sum { |rarity, quantity| quantity * exp.fetch(rarity) } / material.exp_value
  end
end
