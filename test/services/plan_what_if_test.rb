require "test_helper"

class PlanWhatIfTest < ActiveSupport::TestCase
  BANKED = 120

  setup do
    @user = User.create!(email: "what_if@example.com", password: "password123", sol3_phase: 7)
    @aalto = create_plan("Resonator", Resonator.find_by!(name: "Aalto"))
    @kumokiri = create_plan("Weapon", Weapon.find_by!(name: "Kumokiri"))
    [ [ "Shell Credit", 300_000 ], [ "Basic Resonance Potion", 500 ] ].each do |name, quantity|
      @user.inventory_item_for(Material.find_by!(name: name)).update!(quantity: quantity)
    end
  end

  test "a change gives what the optimizer shows once it is really made" do
    {
      skill: { "forte_circuit_target" => 8 },
      level: { target_level: 80 },
      rank: { target_level: 80, target_ascension_rank: 5 }
    }.each do |kind, attributes|
      predicted = what_if.change(@aalto, attributes)
      real = nil
      Plan.transaction(requires_new: true) do
        record = Plan.find(@aalto.id)
        form = PlanForm.from_plan(record)
        form.assign_attributes(attributes)
        assert form.save(@user, nil, record), kind
        real = OptimizerService.call(user: @user, plans: plans)
        raise ActiveRecord::Rollback
      end
      timeline = WaveplateTimeline.call(total: real[:totals][:total_wp], banked: BANKED, weekly_runs: real[:weekly_runs])

      assert_operator predicted.timeline[:total], :<, what_if.before.timeline[:total], kind
      assert_equal real[:totals][:total_runs], predicted.runs, kind
      assert_equal timeline.values_at(:total, :weekly_runs, :minutes), predicted.timeline.values_at(:total, :weekly_runs, :minutes), kind
    end
  end

  test "first gives when the plan is done after it is really moved up" do
    predicted = what_if.first(@kumokiri)
    assert_equal :moved, PlanReorderer.call(plans: plans, plan: @kumokiri, direction: "up")
    steps = PlanPriorityBreakdown.call(user: @user, plans: plans, banked: BANKED)

    assert_equal @kumokiri, steps.first[:plan]
    assert_equal steps.first[:timeline], predicted
  end

  test "there is no order, and no first, for a single plan" do
    single = PlanWhatIf.new(user: @user, plans: [ @aalto ])

    assert_equal [], single.order
    assert_nil single.first(@aalto)
  end

  test "a change the planner refuses gives nil" do
    assert_nil what_if.change(@kumokiri, { target_level: 1, target_ascension_rank: 0 }), "nothing left to plan"
    assert_nil what_if.change(@kumokiri, { target_level: 90, target_ascension_rank: 2 }), "level above the rank's cap"
  end

  test "a change with an unmapped material gives nil" do
    ResonatorMaterialMap.where(resonator_id: @aalto.subject_id, material_type: "boss_drop").delete_all

    assert_nil what_if.change(@aalto, { target_level: 80 })
  end

  test "writes nothing" do
    snapshot = -> { Plan.order(:id).pluck(:id, :plan_data, :position, :updated_at) }
    before = snapshot.call
    selection = plans
    writes = []
    watcher = ->(*, payload) { writes << payload[:sql] if payload[:sql].match?(/\A\s*(INSERT|UPDATE|DELETE)\b/i) }

    ActiveSupport::Notifications.subscribed(watcher, "sql.active_record") do
      subject = PlanWhatIf.new(user: @user, plans: selection, banked: BANKED)
      subject.before
      assert subject.change(selection.first, { target_level: 80 })
      subject.only(selection.first)
      subject.first(selection.last)
    end

    assert_empty writes
    assert_equal before, snapshot.call
    assert_equal before.map(&:second), selection.map(&:plan_data)
  end

  private

  def create_plan(type, subject)
    PlanForm.new(subject_type: type, subject_id: subject.id).save(@user, nil)
  end

  def plans = @user.plans.preload(:subject).by_priority.to_a

  def what_if = @what_if ||= PlanWhatIf.new(user: @user, plans: plans, banked: BANKED)
end
