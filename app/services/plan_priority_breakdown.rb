# For plans in priority order, how much more farming each one adds once the
# plans above it are done: Waveplates for that step, the running total, and how
# long the running total takes. Only meaningful with two or more
# plans (a single plan is the whole optimizer result) and capped so a large
# account does not run the optimizer dozens of times.
class PlanPriorityBreakdown < ApplicationService
  MAX_PLANS = 12

  def initialize(user:, plans:, banked: 0, data: nil)
    @user = user
    @data = data || FarmingData.new(sol3_phase: user.sol3_phase, inventory: user.inventory_items)
    @plans = plans.to_a
    @banked = banked
  end

  def call
    return [] if @plans.size < 2 || @plans.size > MAX_PLANS

    results = @plans.each_index.map { |index| OptimizerService.call(user: @user, plans: @plans.first(index + 1), data: @data) }
    totals = running_totals(results)
    previous = 0
    @plans.each_with_index.map do |plan, index|
      cumulative = totals[index]
      step = { plan: plan, rank: index + 1, waveplates: cumulative - previous, cumulative: cumulative,
               timeline: WaveplateTimeline.call(total: cumulative, banked: @banked, weekly_runs: results[index][:weekly_runs]) }
      previous = cumulative
      step
    end
  end

  private

  # A later plan's boss runs can give enough Shell Credit and EXP to save whole
  # simulation runs, so its total can come out slightly below the one before it.
  # Farming for more plans also covers fewer, so the lower total holds for both.
  def running_totals(results)
    totals = results.map { |result| result[:totals][:total_wp] }
    totals.each_index.map { |index| totals[index..].min }
  end
end
