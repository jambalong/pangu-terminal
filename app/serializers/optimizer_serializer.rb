# The optimizer's result for the API: the same numbers as the site's optimizer
# page, one entry per place to farm.
class OptimizerSerializer
  def initialize(plans:, sol3_phase:, optimizer:, timeline:)
    @plans = plans
    @sol3_phase = sol3_phase
    @optimizer = optimizer
    @timeline = timeline
  end

  def to_h
    {
      plans: @plans.map { |plan| { id: plan.id, subject_name: plan.subject.name, subject_type: plan.subject_type } },
      sol3_phase: @sol3_phase,
      totals: { estimated_runs: @optimizer[:totals][:total_runs], waveplate_cost: @optimizer[:totals][:total_wp] },
      time_needed: time_needed,
      places: places,
      no_extra_runs: no_extra_runs,
      not_counted: deficits_for(locked),
      no_waveplate_source: deficits_for(sourceless)
    }
  end

  private

  def time_needed
    {
      minutes: @timeline[:minutes],
      days: @timeline[:days],
      hours: @timeline[:hours],
      waveplate_bank: @timeline[:banked],
      weekly_boss_runs: @timeline[:weekly_runs],
      limited_by_weekly_claims: @timeline[:weekly_limited]
    }
  end

  def places
    @optimizer[:places].select { |place| place[:stop].runs.positive? }.map do |place|
      stop = place[:stop]
      results = @optimizer[:results].values_at(*place[:material_ids])

      {
        sources: results.first[:sources].keys,
        source_type: stop.source.source_type,
        estimated_runs: stop.runs,
        waveplate_cost: stop.waveplates,
        waveplate_cost_per_run: stop.source.waveplate_cost,
        materials: materials_for(results),
        also_gives: stop.extras.to_h { |material, quantity| [ material.snake_case_name, quantity ] }
      }
    end
  end

  def no_extra_runs
    ids = @optimizer[:places].select { |place| place[:stop].runs.zero? }.flat_map { |place| place[:material_ids] }
    materials_for(@optimizer[:results].values_at(*ids))
  end

  def materials_for(results)
    results.to_h { |result| [ result[:material].snake_case_name, { deficit: result[:deficit], from_other_runs: result[:from_other_runs] } ] }
  end

  # The same split as the label on the site's cards (OptimizersHelper#no_source_label).
  def locked = without_runs.select { |result| result[:material].sources.any? }

  def sourceless = without_runs.reject { |result| result[:material].sources.any? }

  def without_runs = @optimizer[:results].values.select { |result| result[:sources].empty? }

  def deficits_for(results)
    results.to_h { |result| [ result[:material].snake_case_name, result[:deficit] ] }
  end
end
