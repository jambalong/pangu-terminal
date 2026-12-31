# "Ways to finish sooner": small changes to the selected plans and the time each one
# saves. Every number comes from the services the optimizer page uses, run on a
# changed copy of the plan, so it equals what the page shows once the player makes
# that change. Nothing is saved, and no AI is involved.
#
#   FinishSooner.call(user: player, plans: plans, banked: 120)
#
# Returns { before: timeline, options: [Option, ...], checked: number of plans looked at }.
# Options are sorted by time saved. One that saves no time is left out, even when it
# saves Waveplates: weekly claims can set the time instead.
class FinishSooner < ApplicationService
  MAX_PLANS = PlanPriorityBreakdown::MAX_PLANS
  MAX_OPTIONS = 4
  SKILL_STOPS = [ 8, 6 ].freeze
  LEVEL_CAPS = ResonatorAscensionPlanner::ASCENSION_LEVEL_CAPS

  # kind: :skill, :level, :rank or :plan_first. from and to: the target before and after
  # (levels for :rank too, nil for :plan_first). skills: the skills it works for, one at a time.
  # before and after: WaveplateTimeline results; for :plan_first, when that plan is done.
  Option = Data.define(:kind, :plan, :from, :to, :skills, :before, :after, :runs_saved) do
    def minutes_saved = before[:minutes] - after[:minutes]

    # Below zero when the change costs Waveplates but frees weekly claims.
    def waveplates_saved = before[:total] - after[:total]

    # For :rank, the ascension rank left out.
    def rank = LEVEL_CAPS.key(to) + 1
  end

  # A change to one plan: the PlanForm attributes to overwrite.
  Change = Data.define(:kind, :plan, :from, :to, :skills, :attributes)

  def initialize(user:, plans:, banked: 0)
    @what_if = PlanWhatIf.new(user: user, plans: plans, banked: banked)
  end

  def call
    before = @what_if.before.timeline
    checked = @what_if.plans.first(MAX_PLANS)
    return { before: before, options: [], checked: checked.size } if before[:ready]

    # The planners read the same small cost tables for every change.
    options = ActiveRecord::Base.cache do
      checked.flat_map { |plan| changes(plan).filter_map { |change| option_for(change) } } << plan_first
    end
    options = options.compact.select { |option| option.minutes_saved.positive? }
    { before: before, checked: checked.size,
      options: options.sort_by { |option| [ -option.minutes_saved, -option.waveplates_saved ] }.first(MAX_OPTIONS) }
  end

  private

  # None for a plan stored without its levels and ranks.
  def changes(plan)
    form = PlanForm.from_plan(plan)
    return [] if [ form.current_level, form.target_level, form.current_ascension_rank, form.target_ascension_rank ].include?(nil)

    skills = plan.subject_type == "Resonator" ? skill_changes(plan, form) : []
    [ *skills, level_change(plan, form), rank_change(plan, form) ].compact
  end

  # Every skill costs the same, so skills with the same levels are tried once.
  def skill_changes(plan, form)
    levels = PlanForm::SKILLS.group_by { |skill| [ form.public_send("#{skill}_current"), form.public_send("#{skill}_target") ] }
    levels.filter_map do |(current, target), skills|
      next unless current && target && target > current

      stop = SKILL_STOPS.find { |level| level < target }
      next unless stop

      to = [ stop, current ].max
      Change.new(kind: :skill, plan: plan, from: target, to: to, skills: skills, attributes: { "#{skills.first}_target" => to })
    end
  end

  # Same rank, but only the lowest level that rank allows.
  def level_change(plan, form)
    rank = form.target_ascension_rank
    to = [ rank.zero? ? 1 : LEVEL_CAPS.fetch(rank - 1), form.current_level ].max
    return unless to < form.target_level

    Change.new(kind: :level, plan: plan, from: form.target_level, to: to, skills: [], attributes: { target_level: to })
  end

  def rank_change(plan, form)
    rank = form.target_ascension_rank
    return unless rank > form.current_ascension_rank

    to = LEVEL_CAPS.fetch(rank - 1)
    Change.new(kind: :rank, plan: plan, from: form.target_level, to: to, skills: [],
               attributes: { target_level: to, target_ascension_rank: rank - 1 })
  end

  def option_for(change)
    after = @what_if.change(change.plan, change.attributes)
    return unless after

    Option.new(kind: change.kind, plan: change.plan, from: change.from, to: change.to, skills: change.skills,
               before: @what_if.before.timeline, after: after.timeline, runs_saved: @what_if.before.runs - after.runs)
  end

  # The one plan that gains most from going to the top of the list.
  def plan_first
    best = @what_if.order.drop(1).max_by { |step| step[:timeline][:minutes] - @what_if.only(step[:plan]).timeline[:minutes] }
    return unless best

    # Not the plan's time alone: the breakdown can lower a running total.
    Option.new(kind: :plan_first, plan: best[:plan], from: nil, to: nil, skills: [],
               before: best[:timeline], after: @what_if.first(best[:plan]), runs_saved: 0)
  end
end
