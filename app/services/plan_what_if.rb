# What the optimizer would show if the player changed one of the selected plans.
# Runs the same services on a changed copy; nothing is saved.
class PlanWhatIf
  Outcome = Data.define(:runs, :timeline) # timeline: a WaveplateTimeline result

  attr_reader :plans

  def initialize(user:, plans:, banked: 0)
    @user = user
    @plans = plans.to_a
    @banked = banked
    @data = FarmingData.new(sol3_phase: user.sol3_phase, inventory: user.inventory_items)
  end

  # The plans as they are.
  def before
    @before ||= outcome(@plans)
  end

  # The selection with these PlanForm attributes of one plan overwritten. nil when
  # the planner refuses the change (nothing left to plan) or a material is unmapped.
  def change(plan, attributes)
    changed = changed_copy(plan, attributes)
    outcome(@plans.map { |other| other == plan ? changed : other }) if changed
  end

  # That plan alone.
  def only(plan)
    outcome([ plan ])
  end

  # PlanPriorityBreakdown steps; empty for one plan or more than it handles.
  def order
    @order ||= breakdown(@plans)
  end

  # When `plan` is done once moved to the top, as a WaveplateTimeline result.
  def first(plan)
    breakdown([ plan, *@plans.without(plan) ]).first[:timeline] if order.any?
  end

  private

  def changed_copy(plan, attributes)
    form = PlanForm.from_plan(plan)
    form.assign_attributes(attributes)
    plan_data, missing = MissingMaterialReporting.collect { form.plan_data }
    return if missing.any?

    # A JSON round trip, so keys match what comes back from the jsonb column.
    plan.dup.tap { |copy| copy.plan_data = JSON.parse(plan_data.to_json) }
  rescue ResonatorAscensionPlanner::ValidationError, WeaponAscensionPlanner::ValidationError
    nil
  end

  def breakdown(plans)
    PlanPriorityBreakdown.call(user: @user, plans: plans, banked: @banked, data: @data)
  end

  def outcome(plans)
    result = OptimizerService.call(user: @user, plans: plans, data: @data)
    Outcome.new(
      runs: result[:totals][:total_runs],
      timeline: WaveplateTimeline.call(total: result[:totals][:total_wp], banked: @banked, weekly_runs: result[:weekly_runs])
    )
  end
end
